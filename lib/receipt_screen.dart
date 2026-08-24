import 'package:flutter/material.dart';

class ReceiptScreen extends StatelessWidget {
  const ReceiptScreen({super.key});

  static const Color blackColor = Colors.black;
  static const Color whiteColor = Colors.white;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: whiteColor,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(15, 8, 15, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(),
              const SizedBox(height: 15),

              _buildInvoiceInformation(),
              const SizedBox(height: 15),

              const _InvoiceItemsTable(),
              const SizedBox(height: 30),

              _buildPaymentAndTotals(),

              // const Spacer(),
              const SizedBox(height: 30),

              _buildFooter(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 100,
          height: 38,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Image.asset(
                'assets/images/logo.png',
                width: 38,
                height: 32,
                fit: BoxFit.contain,
                colorBlendMode: BlendMode.srcIn,
                errorBuilder: (_, _, _) {
                  return const SizedBox(
                    width: 38,
                    child: Text(
                      'Logo',
                      style: TextStyle(color: Colors.black, fontSize: 8, fontWeight: FontWeight.bold),
                    ),
                  );
                },
              ),
              const SizedBox(width: 4),
              const Flexible(
                child: Text(
                  'Kompass\nEgypt',
                  style: TextStyle(color: Colors.black, fontSize: 8, height: 1.1, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        const Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.topCenter,
            child: Text(
              'PROFORMA Cancelled Invoice INV/25-26/0031',
              maxLines: 1,
              style: TextStyle(color: Colors.black, fontSize: 20, fontWeight: FontWeight.w500),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildInvoiceInformation() {
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.black, width: 1),
      ),
      child: const Row(
        children: [
          Expanded(
            child: _InformationCell(title: 'Invoice Date', value: '08/07/2026'),
          ),
          Expanded(
            child: _InformationCell(title: 'Source', value: 'SFC/2026/00004'),
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentAndTotals() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Expanded(
          flex: 56,
          child: Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: 'Payment Communication: ',
                    style: TextStyle(color: Colors.black, fontSize: 10),
                  ),
                  TextSpan(
                    text: 'INV/25-26/0031',
                    style: TextStyle(color: Colors.black, fontSize: 10, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          flex: 44,
          child: Align(
            alignment: Alignment.topRight,
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 230), child: const _TotalsTable()),
          ),
        ),
      ],
    );
  }

  Widget _buildFooter() {
    return const Column(
      children: [
        Divider(color: Colors.black, thickness: 1.3, height: 1.3),
        SizedBox(height: 6),
        Text(
          '01212534700',
          style: TextStyle(color: Colors.black, fontSize: 9, fontWeight: FontWeight.w500),
        ),
      ],
    );
  }
}

class _InformationCell extends StatelessWidget {
  final String title;
  final String value;

  const _InformationCell({required this.title, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          title,
          style: const TextStyle(color: Colors.black, fontSize: 9, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(color: Colors.black, fontSize: 9, fontWeight: FontWeight.w500),
        ),
      ],
    );
  }
}

class _InvoiceItemsTable extends StatelessWidget {
  const _InvoiceItemsTable();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: Colors.black, width: 0.8),
        borderRadius: BorderRadius.circular(7),
      ),
      clipBehavior: Clip.antiAlias,
      child: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _InvoiceTableRow(isHeader: true, values: ['DESCRIPTION', 'QUANTITY', 'UNIT PRICE', 'TAXES', 'AMOUNT']),
          _InvoiceTableRow(values: ['Tuition Fee - Tuition Fee', '1.00', '25,000.00', '', '25,000.00 LE']),
        ],
      ),
    );
  }
}

class _InvoiceTableRow extends StatelessWidget {
  final bool isHeader;
  final List<String> values;

  const _InvoiceTableRow({required this.values, this.isHeader = false});

  @override
  Widget build(BuildContext context) {
    const List<int> flexValues = [32, 19, 18, 11, 20];

    return Container(
      height: isHeader ? 27 : 28,
      decoration: BoxDecoration(
        color: isHeader ? Colors.black : Colors.white,
        border: isHeader ? const Border(bottom: BorderSide(color: Colors.black, width: 0.8)) : null,
      ),
      child: Row(
        children: List.generate(values.length, (index) {
          final bool isLast = index == values.length - 1;
          final bool alignRight = index != 0;

          return Expanded(
            flex: flexValues[index],
            child: Container(
              height: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 5),
              alignment: alignRight ? Alignment.centerRight : Alignment.centerLeft,
              decoration: BoxDecoration(
                border: isLast ? null : Border(right: BorderSide(color: isHeader ? Colors.white : Colors.black, width: 0.8)),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: alignRight ? Alignment.centerRight : Alignment.centerLeft,
                child: Text(
                  values[index],
                  maxLines: 1,
                  style: TextStyle(
                    color: isHeader ? Colors.white : Colors.black,
                    fontSize: isHeader ? 10 : 9,
                    fontWeight: isHeader ? FontWeight.bold : FontWeight.w500,
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _TotalsTable extends StatelessWidget {
  const _TotalsTable();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: Colors.black, width: 0.8),
        borderRadius: BorderRadius.circular(2),
      ),
      clipBehavior: Clip.antiAlias,
      child: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _TotalRow(title: 'Untaxed Amount', value: '25,000.00 LE'),
          _TotalRow(title: 'Total', value: '25,000.00 LE', highlighted: true),
        ],
      ),
    );
  }
}

class _TotalRow extends StatelessWidget {
  final String title;
  final String value;
  final bool highlighted;

  const _TotalRow({required this.title, required this.value, this.highlighted = false});

  @override
  Widget build(BuildContext context) {
    final Color backgroundColor = highlighted ? Colors.black : Colors.white;

    final Color textColor = highlighted ? Colors.white : Colors.black;

    final Color dividerColor = highlighted ? Colors.white : Colors.black;

    return Container(
      height: 27,
      color: backgroundColor,
      child: Row(
        children: [
          Expanded(
            flex: 56,
            child: Container(
              height: double.infinity,
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 5),
              decoration: BoxDecoration(
                border: Border(
                  right: BorderSide(color: dividerColor, width: 0.8),
                  bottom: highlighted ? BorderSide.none : const BorderSide(color: Colors.black, width: 0.8),
                ),
              ),
              child: Text(
                title,
                style: TextStyle(color: textColor, fontSize: 9, fontWeight: highlighted ? FontWeight.bold : FontWeight.w500),
              ),
            ),
          ),
          Expanded(
            flex: 44,
            child: Container(
              height: double.infinity,
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.symmetric(horizontal: 5),
              decoration: BoxDecoration(
                border: Border(bottom: highlighted ? BorderSide.none : const BorderSide(color: Colors.black, width: 0.8)),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  value,
                  style: TextStyle(color: textColor, fontSize: 9, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
