import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_esc_pos_utils/flutter_esc_pos_utils.dart';
import 'package:flutter_pos_printer_platform_image_3/flutter_pos_printer_platform_image_3.dart';
import 'package:image/image.dart' as img;
import 'package:permission_handler/permission_handler.dart';
import 'package:print_receipt_demo/receipt_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const String printerIp = '192.168.1.101';
  static const int printerPort = 9100;
  static const int printerImageWidth = 576;

  final GlobalKey _receiptKey = GlobalKey();
  final PrinterManager _printerManager = PrinterManager.instance;

  PrinterType _printerType = PrinterType.network;

  bool _isBle = false;
  bool _isPrinting = false;
  bool _isScanning = false;
  bool _isConnectingBluetooth = false;
  bool _isTesting = false;

  final List<PrinterDevice> _bluetoothPrinters = [];

  PrinterDevice? _selectedBluetoothPrinter;

  BTStatus _bluetoothStatus = BTStatus.none;

  String? _connectedBluetoothAddress;

  StreamSubscription<PrinterDevice>? _discoverySubscription;
  StreamSubscription<BTStatus>? _bluetoothStatusSubscription;

  Timer? _scanTimer;

  bool get _isBluetoothConnected {
    return _bluetoothStatus == BTStatus.connected && _selectedBluetoothPrinter != null && _connectedBluetoothAddress == _selectedBluetoothPrinter!.address;
  }

  String _printerName(PrinterDevice printer) {
    final String name = printer.name.trim();

    if (name.isEmpty) {
      return 'Unknown Printer';
    }

    return name;
  }

  @override
  void initState() {
    super.initState();

    if (Platform.isIOS) {
      _isBle = true;
    }

    _bluetoothStatus = _printerManager.currentStatusBT;

    _bluetoothStatusSubscription = _printerManager.stateBluetooth.listen((BTStatus status) {
      debugPrint('Bluetooth status: $status');

      if (!mounted) return;

      setState(() {
        _bluetoothStatus = status;

        if (status == BTStatus.connected) {
          _connectedBluetoothAddress = _selectedBluetoothPrinter?.address;

          _isConnectingBluetooth = false;
        }

        if (status == BTStatus.none) {
          _connectedBluetoothAddress = null;

          _isConnectingBluetooth = false;
        }
      });
    });
  }

  @override
  void dispose() {
    _scanTimer?.cancel();
    _discoverySubscription?.cancel();
    _bluetoothStatusSubscription?.cancel();

    super.dispose();
  }

  // ============================================================
  // PERMISSIONS
  // ============================================================

  Future<bool> _requestBluetoothPermissions() async {
    if (!Platform.isAndroid) {
      return true;
    }

    final PermissionStatus scanStatus = await Permission.bluetoothScan.request();

    final PermissionStatus connectStatus = await Permission.bluetoothConnect.request();

    debugPrint('Bluetooth Scan Permission: $scanStatus');

    debugPrint('Bluetooth Connect Permission: $connectStatus');

    if (scanStatus.isGranted && connectStatus.isGranted) {
      return true;
    }

    final PermissionStatus locationStatus = await Permission.locationWhenInUse.request();

    debugPrint('Location Permission: $locationStatus');

    if (locationStatus.isGranted) {
      return true;
    }

    if (scanStatus.isPermanentlyDenied || connectStatus.isPermanentlyDenied || locationStatus.isPermanentlyDenied) {
      if (mounted) {
        _showPermissionSettingsDialog();
      }
    }

    return false;
  }

  void _showPermissionSettingsDialog() {
    showDialog(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Bluetooth Permission'),
          content: const Text(
            'Bluetooth permission is disabled. '
            'Please allow Nearby Devices permission '
            'from the app settings.',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext);
              },
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                Navigator.pop(dialogContext);

                await openAppSettings();
              },
              child: const Text('Open Settings'),
            ),
          ],
        );
      },
    );
  }

  // ============================================================
  // RECEIPT CAPTURE
  // ============================================================

  Future<Uint8List> _captureReceipt() async {
    await WidgetsBinding.instance.endOfFrame;

    final BuildContext? receiptContext = _receiptKey.currentContext;

    if (receiptContext == null) {
      throw Exception('Receipt is not ready.');
    }

    final RenderObject? renderObject = receiptContext.findRenderObject();

    if (renderObject is! RenderRepaintBoundary) {
      throw Exception('Cannot capture the receipt.');
    }

    final ui.Image capturedImage = await renderObject.toImage(pixelRatio: 2);

    final ByteData? byteData = await capturedImage.toByteData(format: ui.ImageByteFormat.png);

    if (byteData == null) {
      throw Exception('Failed to convert receipt to image.');
    }

    return byteData.buffer.asUint8List();
  }

  // ============================================================
  // GENERATE RECEIPT
  // XP-P323B CHANGES HERE
  // ============================================================

  Future<List<int>> _generateReceiptBytes() async {
    final Uint8List receiptPng = await _captureReceipt();

    final img.Image? decodedImage = img.decodeImage(receiptPng);

    if (decodedImage == null) {
      throw Exception('Failed to decode receipt image.');
    }

    final img.Image resizedImage = img.copyResize(decodedImage, width: printerImageWidth, interpolation: img.Interpolation.linear);

    final img.Image grayscaleImage = img.grayscale(resizedImage);

    final CapabilityProfile profile = await CapabilityProfile.load();

    final Generator generator = Generator(PaperSize.mm80, profile);

    final List<int> bytes = [];

    // Reset printer first.
    bytes.addAll(generator.reset());

    /*
     * IMPORTANT FOR XP-P323B
     *
     * We use generator.image() instead of
     * imageRaster(bitImageRaster).
     *
     * This uses the more traditional ESC/POS
     * bitmap command and is usually more
     * compatible with portable printers.
     */
    bytes.addAll(generator.image(grayscaleImage, align: PosAlign.center));

    // Feed paper.
    bytes.addAll(generator.feed(5));

    /*
     * DO NOT CUT.
     *
     * XP-P323B does not need the cutter
     * command for this test.
     */

    return bytes;
  }

  // ============================================================
  // BLUETOOTH SCAN
  // ============================================================

  Future<void> _scanBluetoothPrinters() async {
    if (Platform.isWindows) {
      _showMessage('Bluetooth printing is not supported on Windows.', isError: true);

      return;
    }

    final bool permissionGranted = await _requestBluetoothPermissions();

    if (!permissionGranted) {
      _showMessage('Bluetooth permission is required.', isError: true);

      return;
    }

    await _discoverySubscription?.cancel();

    _scanTimer?.cancel();

    if (!mounted) return;

    setState(() {
      _bluetoothPrinters.clear();
      _selectedBluetoothPrinter = null;
      _isScanning = true;
    });

    debugPrint('================================================');

    debugPrint('Bluetooth Scan Started');

    debugPrint('Mode: ${_isBle ? "BLE" : "Classic"}');

    debugPrint('================================================');

    try {
      _discoverySubscription = _printerManager
          .discovery(type: PrinterType.bluetooth, isBle: _isBle)
          .listen(
            (PrinterDevice device) {
              debugPrint('FOUND PRINTER');

              debugPrint('Name: ${device.name}');

              debugPrint('Address: ${device.address}');

              debugPrint('--------------------------------');

              final String? address = device.address;

              final bool exists = _bluetoothPrinters.any((printer) {
                if (address != null) {
                  return printer.address == address;
                }

                return printer.name == device.name;
              });

              if (!exists && mounted) {
                setState(() {
                  _bluetoothPrinters.add(device);
                });
              }
            },
            onError: (error) {
              debugPrint('Bluetooth discovery error: $error');

              if (!mounted) return;

              setState(() {
                _isScanning = false;
              });

              _showMessage(error.toString(), isError: true);
            },
            onDone: () {
              debugPrint('Bluetooth discovery finished.');

              debugPrint(
                'Printers found: '
                '${_bluetoothPrinters.length}',
              );

              if (!mounted) return;

              setState(() {
                _isScanning = false;
              });
            },
          );

      _scanTimer = Timer(Duration(seconds: _isBle ? 10 : 5), () async {
        await _discoverySubscription?.cancel();

        if (!mounted) return;

        setState(() {
          _isScanning = false;
        });

        debugPrint('Bluetooth scan timeout.');

        debugPrint(
          'Printers found: '
          '${_bluetoothPrinters.length}',
        );
      });
    } catch (error) {
      debugPrint('Bluetooth scan exception: $error');

      if (!mounted) return;

      setState(() {
        _isScanning = false;
      });

      _showMessage(error.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  // ============================================================
  // SELECT BLUETOOTH
  // ============================================================

  Future<void> _selectBluetoothPrinter(PrinterDevice printer) async {
    if (_selectedBluetoothPrinter?.address == printer.address) {
      return;
    }

    if (_bluetoothStatus == BTStatus.connected) {
      try {
        await _printerManager.disconnect(type: PrinterType.bluetooth);
      } catch (_) {}
    }

    if (!mounted) return;

    setState(() {
      _selectedBluetoothPrinter = printer;

      _connectedBluetoothAddress = null;

      _bluetoothStatus = BTStatus.none;
    });
  }

  // ============================================================
  // CONNECT BLUETOOTH
  // ============================================================

  Future<void> _connectBluetoothPrinter() async {
    final PrinterDevice? printer = _selectedBluetoothPrinter;

    if (printer == null) {
      throw Exception('Please select a Bluetooth printer.');
    }

    final String? address = printer.address;

    if (address == null || address.isEmpty) {
      throw Exception('Selected printer does not have a Bluetooth address.');
    }

    final bool permissionGranted = await _requestBluetoothPermissions();

    if (!permissionGranted) {
      throw Exception('Bluetooth permission is required.');
    }

    if (_isBluetoothConnected) {
      return;
    }

    if (_bluetoothStatus == BTStatus.connected) {
      try {
        await _printerManager.disconnect(type: PrinterType.bluetooth);

        await Future<void>.delayed(const Duration(milliseconds: 300));
      } catch (_) {}
    }

    if (!mounted) return;

    setState(() {
      _isConnectingBluetooth = true;
    });

    debugPrint('Connecting to Bluetooth printer...');

    debugPrint('Name: ${printer.name}');

    debugPrint('Address: $address');

    debugPrint('BLE: $_isBle');

    try {
      final bool connectionStarted = await _printerManager.connect(
        type: PrinterType.bluetooth,
        model: BluetoothPrinterInput(name: printer.name, address: address, isBle: _isBle, autoConnect: false),
      );

      debugPrint('Connection started: $connectionStarted');

      if (!connectionStarted) {
        throw Exception('Could not connect to Bluetooth printer.');
      }

      if (_printerManager.currentStatusBT != BTStatus.connected) {
        try {
          await _printerManager.stateBluetooth.firstWhere((status) => status == BTStatus.connected).timeout(const Duration(seconds: 12));
        } on TimeoutException {
          throw Exception('Bluetooth printer connection timed out.');
        }
      }

      _connectedBluetoothAddress = address;

      if (!mounted) return;

      setState(() {
        _bluetoothStatus = BTStatus.connected;

        _isConnectingBluetooth = false;
      });

      _showMessage('Connected to ${_printerName(printer)}', isError: false);
    } catch (error) {
      if (mounted) {
        setState(() {
          _isConnectingBluetooth = false;
        });
      }

      rethrow;
    }
  }

  // ============================================================
  // DISCONNECT
  // ============================================================

  Future<void> _disconnectBluetooth() async {
    try {
      await _printerManager.disconnect(type: PrinterType.bluetooth);

      if (!mounted) return;

      setState(() {
        _connectedBluetoothAddress = null;

        _bluetoothStatus = BTStatus.none;
      });

      _showMessage('Bluetooth printer disconnected.', isError: false);
    } catch (error) {
      if (!mounted) return;

      _showMessage(error.toString(), isError: true);
    }
  }

  // ============================================================
  // CHANGE BLUETOOTH MODE
  // ============================================================

  Future<void> _changeBluetoothMode(bool isBle) async {
    if (_isBle == isBle) {
      return;
    }

    _scanTimer?.cancel();

    await _discoverySubscription?.cancel();

    if (_bluetoothStatus == BTStatus.connected) {
      try {
        await _printerManager.disconnect(type: PrinterType.bluetooth);
      } catch (_) {}
    }

    if (!mounted) return;

    setState(() {
      _isBle = isBle;

      _bluetoothPrinters.clear();

      _selectedBluetoothPrinter = null;

      _connectedBluetoothAddress = null;

      _bluetoothStatus = BTStatus.none;

      _isScanning = false;
    });

    await _scanBluetoothPrinters();
  }

  // ============================================================
  // TEST ESC/POS
  // ============================================================

  Future<void> _testBluetoothPrinter() async {
    if (_isTesting) return;

    if (_selectedBluetoothPrinter == null) {
      _showMessage('Select a Bluetooth printer first.', isError: true);

      return;
    }

    setState(() {
      _isTesting = true;
    });

    try {
      if (!_isBluetoothConnected) {
        await _connectBluetoothPrinter();
      }

      final CapabilityProfile profile = await CapabilityProfile.load();

      final Generator generator = Generator(PaperSize.mm80, profile);

      final List<int> bytes = [];

      bytes.addAll(generator.reset());

      bytes.addAll(
        generator.text(
          'XP-P323B TEST',
          styles: const PosStyles(align: PosAlign.center, bold: true, height: PosTextSize.size2, width: PosTextSize.size2),
        ),
      );

      bytes.addAll(generator.feed(1));

      bytes.addAll(generator.text('Bluetooth ESC/POS', styles: const PosStyles(align: PosAlign.center)));

      bytes.addAll(generator.text('Printer is working!', styles: const PosStyles(align: PosAlign.center)));

      bytes.addAll(generator.feed(5));

      debugPrint('Sending TEST: ${bytes.length} bytes');

      await Future<void>.delayed(const Duration(milliseconds: 700));

      final bool sent = await _printerManager.send(type: PrinterType.bluetooth, bytes: bytes);

      debugPrint('TEST sent result: $sent');

      if (!sent) {
        throw Exception('Printer did not accept the test.');
      }

      if (!mounted) return;

      _showMessage('ESC/POS test sent.', isError: false);
    } catch (error) {
      debugPrint('TEST ERROR: $error');

      if (!mounted) return;

      _showMessage(error.toString().replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) {
        setState(() {
          _isTesting = false;
        });
      }
    }
  }

  // ============================================================
  // PRINT RECEIPT
  // ============================================================

  Future<void> _printReceipt() async {
    if (_isPrinting) return;

    setState(() {
      _isPrinting = true;
    });

    bool networkPrinterConnected = false;

    try {
      final List<int> receiptBytes = await _generateReceiptBytes();

      // ========================================================
      // NETWORK
      // ========================================================

      if (_printerType == PrinterType.network) {
        networkPrinterConnected = await _printerManager.connect(
          type: PrinterType.network,
          model: TcpPrinterInput(ipAddress: printerIp, port: printerPort, timeout: const Duration(seconds: 8)),
        );

        if (!networkPrinterConnected) {
          throw Exception(
            'Cannot connect to printer '
            '$printerIp:$printerPort',
          );
        }

        await Future<void>.delayed(const Duration(milliseconds: 300));

        final bool sent = await _printerManager.send(type: PrinterType.network, bytes: receiptBytes);

        if (!sent) {
          throw Exception('The network printer did not accept the receipt.');
        }

        if (!mounted) return;

        _showMessage('Receipt sent successfully to $printerIp', isError: false);
      }
      // ========================================================
      // BLUETOOTH
      // ========================================================
      else if (_printerType == PrinterType.bluetooth) {
        if (_selectedBluetoothPrinter == null) {
          throw Exception('Please select a Bluetooth printer first.');
        }

        if (!_isBluetoothConnected) {
          await _connectBluetoothPrinter();
        }

        /*
         * XP-P323B:
         * Give Bluetooth/SPP connection time
         * before sending the image.
         */
        await Future<void>.delayed(const Duration(seconds: 1));

        debugPrint(
          'Sending receipt: '
          '${receiptBytes.length} bytes',
        );

        final bool sent = await _printerManager.send(type: PrinterType.bluetooth, bytes: receiptBytes);

        debugPrint('Bluetooth receipt result: $sent');

        if (!sent) {
          throw Exception('The Bluetooth printer did not accept the receipt.');
        }

        if (!mounted) return;

        _showMessage(
          'Receipt sent to '
          '${_printerName(_selectedBluetoothPrinter!)}',
          isError: false,
        );
      }
    } catch (error) {
      debugPrint('Print error: $error');

      if (!mounted) return;

      _showMessage(error.toString().replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (networkPrinterConnected) {
        try {
          await _printerManager.disconnect(type: PrinterType.network, delayMs: 500);
        } catch (_) {}
      }

      if (mounted) {
        setState(() {
          _isPrinting = false;
        });
      }
    }
  }

  // ============================================================
  // STATUS
  // ============================================================

  String get _bluetoothStatusText {
    if (_isConnectingBluetooth || _bluetoothStatus == BTStatus.connecting) {
      return 'Connecting...';
    }

    if (_isBluetoothConnected) {
      return 'Connected';
    }

    return 'Disconnected';
  }

  Color get _bluetoothStatusColor {
    if (_isBluetoothConnected) {
      return const Color(0xFF067647);
    }

    if (_isConnectingBluetooth || _bluetoothStatus == BTStatus.connecting) {
      return const Color(0xFFB54708);
    }

    return const Color(0xFFB42318);
  }

  IconData get _bluetoothStatusIcon {
    if (_isBluetoothConnected) {
      return Icons.bluetooth_connected_rounded;
    }

    if (_isConnectingBluetooth || _bluetoothStatus == BTStatus.connecting) {
      return Icons.bluetooth_searching_rounded;
    }

    return Icons.bluetooth_disabled_rounded;
  }

  // ============================================================
  // MESSAGE
  // ============================================================

  void _showMessage(String message, {required bool isError}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(isError ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded, color: Colors.white),
              const SizedBox(width: 10),
              Expanded(child: Text(message)),
            ],
          ),
          backgroundColor: isError ? const Color(0xFFB42318) : const Color(0xFF067647),
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.all(16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
  }

  // ============================================================
  // BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF3F4F6),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
          child: Column(
            children: [
              _buildHeader(),

              const SizedBox(height: 16),

              _buildPrinterSelector(),

              if (_printerType == PrinterType.bluetooth) ...[const SizedBox(height: 12), _buildBluetoothPanel()],

              const SizedBox(height: 16),

              Expanded(child: _buildReceiptPreview()),

              const SizedBox(height: 16),

              _buildPrintButton(),
            ],
          ),
        ),
      ),
    );
  }

  // ============================================================
  // HEADER
  // ============================================================

  Widget _buildHeader() {
    return Row(
      children: [
        Container(
          width: 50,
          height: 50,
          decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(15)),
          child: const Icon(Icons.receipt_long_rounded, color: Colors.white, size: 27),
        ),

        const SizedBox(width: 12),

        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Receipt Preview',
                style: TextStyle(color: Colors.black, fontSize: 20, fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 3),
              Text('Review the receipt before printing', style: TextStyle(color: Colors.black54, fontSize: 13)),
            ],
          ),
        ),

        _buildConnectionBadge(),
      ],
    );
  }

  Widget _buildConnectionBadge() {
    if (_printerType == PrinterType.network) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.black12),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.wifi_rounded, size: 17),
            SizedBox(width: 6),
            Text(printerIp, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ],
        ),
      );
    }

    final Color color = _bluetoothStatusColor;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withOpacity(.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(_bluetoothStatusIcon, size: 17, color: color),
          const SizedBox(width: 6),
          Text(
            _bluetoothStatusText,
            style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // PRINTER SELECTOR
  // ============================================================

  Widget _buildPrinterSelector() {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 500),
      child: Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.black12),
        ),
        child: Row(
          children: [
            Expanded(
              child: _printerTypeButton(type: PrinterType.network, icon: Icons.wifi_rounded, title: 'Network'),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: _printerTypeButton(type: PrinterType.bluetooth, icon: Icons.bluetooth_rounded, title: 'Bluetooth'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _printerTypeButton({required PrinterType type, required IconData icon, required String title}) {
    final bool selected = _printerType == type;

    return InkWell(
      onTap: () async {
        if (_printerType == type) {
          return;
        }

        if (type == PrinterType.bluetooth) {
          if (Platform.isWindows) {
            _showMessage('Bluetooth printing is not supported on Windows.', isError: true);

            return;
          }

          if (Platform.isIOS) {
            _isBle = true;
          }
        }

        if (_printerType == PrinterType.bluetooth && _bluetoothStatus == BTStatus.connected) {
          await _disconnectBluetooth();
        }

        if (!mounted) return;

        setState(() {
          _printerType = type;
        });

        if (type == PrinterType.bluetooth && _bluetoothPrinters.isEmpty) {
          await _scanBluetoothPrinters();
        }
      },
      borderRadius: BorderRadius.circular(10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 44,
        decoration: BoxDecoration(color: selected ? Colors.black : Colors.white, borderRadius: BorderRadius.circular(10)),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 19, color: selected ? Colors.white : Colors.black87),
            const SizedBox(width: 8),
            Text(
              title,
              style: TextStyle(color: selected ? Colors.white : Colors.black87, fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }

  // ============================================================
  // BLUETOOTH PANEL
  // ============================================================

  Widget _buildBluetoothPanel() {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 500, maxHeight: 390),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.black12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildBluetoothHeader(),

            const SizedBox(height: 10),

            if (!Platform.isIOS) _buildBluetoothModeSelector(),

            if (!Platform.isIOS) const SizedBox(height: 10),

            _buildBluetoothInfo(),

            const SizedBox(height: 8),

            if (_bluetoothPrinters.isEmpty) _buildNoBluetoothPrinters() else Flexible(child: _buildBluetoothPrinterList()),

            if (_selectedBluetoothPrinter != null) ...[
              const SizedBox(height: 10),

              _buildBluetoothConnectionButton(),

              if (_isBluetoothConnected) ...[const SizedBox(height: 8), _buildTestPrinterButton()],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBluetoothHeader() {
    return Row(
      children: [
        const Expanded(
          child: Text('Bluetooth Printers', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
        ),
        TextButton.icon(
          onPressed: _isScanning ? null : _scanBluetoothPrinters,
          icon: _isScanning
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.refresh_rounded, size: 19),
          label: Text(_isScanning ? 'Scanning...' : 'Scan'),
        ),
      ],
    );
  }

  // ============================================================
  // CLASSIC / BLE
  // ============================================================

  Widget _buildBluetoothModeSelector() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: const Color(0xFFF3F4F6), borderRadius: BorderRadius.circular(10)),
      child: Row(
        children: [
          Expanded(
            child: _bluetoothModeButton(
              title: 'Classic',
              icon: Icons.bluetooth_rounded,
              selected: !_isBle,
              onTap: () {
                _changeBluetoothMode(false);
              },
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _bluetoothModeButton(
              title: 'BLE',
              icon: Icons.bluetooth_searching_rounded,
              selected: _isBle,
              onTap: () {
                _changeBluetoothMode(true);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _bluetoothModeButton({required String title, required IconData icon, required bool selected, required VoidCallback onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: selected ? [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 5)] : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 17),
            const SizedBox(width: 6),
            Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  Widget _buildBluetoothInfo() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(color: const Color(0xFFF9FAFB), borderRadius: BorderRadius.circular(9)),
      child: Text(
        _isBle ? 'BLE scans nearby Bluetooth Low Energy devices.' : 'Classic is recommended for the XP-P323B. Make sure the printer is in ESC/POS mode.',
        style: const TextStyle(color: Colors.black54, fontSize: 11, height: 1.35),
      ),
    );
  }

  Widget _buildNoBluetoothPrinters() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        children: [
          Icon(_isScanning ? Icons.bluetooth_searching_rounded : Icons.print_disabled_rounded, size: 34, color: Colors.grey.shade400),
          const SizedBox(height: 8),
          Text(_isScanning ? 'Searching for printers...' : 'No Bluetooth printers found', style: const TextStyle(color: Colors.black54, fontSize: 13)),
        ],
      ),
    );
  }

  Widget _buildBluetoothPrinterList() {
    return ListView.separated(
      shrinkWrap: true,
      itemCount: _bluetoothPrinters.length,
      separatorBuilder: (context, index) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final PrinterDevice printer = _bluetoothPrinters[index];

        final bool selected = _selectedBluetoothPrinter?.address == printer.address;

        final bool connected = selected && _isBluetoothConnected;

        return InkWell(
          onTap: () {
            _selectBluetoothPrinter(printer);
          },
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: selected ? Colors.black : const Color(0xFFF3F4F6), borderRadius: BorderRadius.circular(10)),
                  child: Icon(Icons.print_rounded, color: selected ? Colors.white : Colors.black87, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_printerName(printer), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 3),
                      Text(printer.address ?? 'No address', style: const TextStyle(fontSize: 11, color: Colors.black54)),
                      if (connected) ...[
                        const SizedBox(height: 3),
                        const Text(
                          'Connected',
                          style: TextStyle(color: Color(0xFF067647), fontSize: 11, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ],
                  ),
                ),
                if (selected)
                  Icon(
                    connected ? Icons.bluetooth_connected_rounded : Icons.check_circle_rounded,
                    color: connected ? const Color(0xFF067647) : Colors.black,
                    size: 22,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildBluetoothConnectionButton() {
    return SizedBox(
      width: double.infinity,
      height: 42,
      child: _isBluetoothConnected
          ? OutlinedButton.icon(onPressed: _disconnectBluetooth, icon: const Icon(Icons.bluetooth_disabled_rounded), label: const Text('Disconnect Printer'))
          : ElevatedButton.icon(
              onPressed: _isConnectingBluetooth
                  ? null
                  : () async {
                      try {
                        await _connectBluetoothPrinter();
                      } catch (error) {
                        if (!mounted) {
                          return;
                        }

                        _showMessage(error.toString().replaceFirst('Exception: ', ''), isError: true);
                      }
                    },
              style: ElevatedButton.styleFrom(backgroundColor: Colors.black, foregroundColor: Colors.white),
              icon: _isConnectingBluetooth
                  ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.bluetooth_connected_rounded),
              label: Text(_isConnectingBluetooth ? 'Connecting...' : 'Connect Printer'),
            ),
    );
  }

  Widget _buildTestPrinterButton() {
    return SizedBox(
      width: double.infinity,
      height: 42,
      child: OutlinedButton.icon(
        onPressed: _isTesting ? null : _testBluetoothPrinter,
        icon: _isTesting ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.science_outlined),
        label: Text(_isTesting ? 'Testing...' : 'Test ESC/POS'),
      ),
    );
  }

  // ============================================================
  // RECEIPT PREVIEW
  // ============================================================

  Widget _buildReceiptPreview() {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Center(
            child: Container(
              width: 450,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.black.withOpacity(0.08)),
                boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.08), blurRadius: 25, offset: const Offset(0, 10))],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(13),
                child: RepaintBoundary(
                  key: _receiptKey,
                  child: const SizedBox(width: 430, height: 500, child: ReceiptScreen()),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // ============================================================
  // PRINT BUTTON
  // ============================================================

  Widget _buildPrintButton() {
    bool enabled = !_isPrinting;

    if (_printerType == PrinterType.bluetooth && _selectedBluetoothPrinter == null) {
      enabled = false;
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 500),
      child: SizedBox(
        width: double.infinity,
        height: 56,
        child: ElevatedButton(
          onPressed: enabled ? _printReceipt : null,
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            disabledBackgroundColor: Colors.black54,
            disabledForegroundColor: Colors.white,
            elevation: 4,
            shadowColor: Colors.black38,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
          ),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: _isPrinting
                ? const Row(
                    key: ValueKey('printing'),
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(width: 21, height: 21, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)),
                      SizedBox(width: 12),
                      Text('Printing...', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    ],
                  )
                : Row(
                    key: const ValueKey('print'),
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(_printerType == PrinterType.bluetooth ? Icons.bluetooth_connected_rounded : Icons.print_rounded, size: 23),
                      const SizedBox(width: 10),
                      Text(
                        _printerType == PrinterType.bluetooth ? 'Print via Bluetooth' : 'Print via Network',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
