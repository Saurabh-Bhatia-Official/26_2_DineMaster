import 'package:flutter/material.dart';
import 'dart:async';
import 'package:dine_master/core/theme/app_colors.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../core/database/database_helper.dart';
import '../core/api/api_mode.dart';
import '../repositories/table_repository.dart';
import '../repositories/order_api_repository.dart';
import '../models/order_model.dart';
import '../services/sync_service.dart';
import '../services/dashboard_activity.dart';
import '../widgets/app_loaders.dart';
import '../widgets/responsive_dialog.dart';
import 'pdf_preview_screen.dart';

class OrdersHistoryScreen extends StatefulWidget {
  const OrdersHistoryScreen({super.key});

  @override
  State<OrdersHistoryScreen> createState() => _OrdersHistoryScreenState();
}

class _OrdersHistoryScreenState extends State<OrdersHistoryScreen> {
  List<Map<String, dynamic>> _orders = [];
  bool _isLoading = true;
  final TableRepository _tableRepository = TableRepository();
  final OrderApiRepository _orderApiRepository = const OrderApiRepository();
  StreamSubscription? _syncSubscription;

  // Search & Filter state
  final TextEditingController _searchController = TextEditingController();
  DateTimeRange? _selectedDateRange;
  String _selectedOrderType = 'All';
  String _selectedPaymentStatus = 'All';
  String _selectedOrderStatus = 'All';

  @override
  void initState() {
    super.initState();
    DashboardActivity.register('/dashboard/orders', _loadOrders);
    // Default to last 30 days
    _selectedDateRange = DateTimeRange(
      start: DateTime.now().subtract(const Duration(days: 30)),
      end: DateTime.now(),
    );
    _loadOrders();

    _syncSubscription = SyncService.instance.syncEvents.listen((_) {
      if (mounted && DashboardActivity.isActive('/dashboard/orders')) {
        _loadOrders();
      }
    });
  }

  @override
  void dispose() {
    DashboardActivity.unregister('/dashboard/orders');
    _syncSubscription?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadOrders() async {
    setState(() => _isLoading = true);
    try {
      if (await _useBackendApi()) {
        final orders = await _orderApiRepository.getOrders(
          DatabaseHelper.currentRestaurantId ?? 1,
        );
        final filtered = orders.where(_matchesOnlineFilters).map((order) {
          final map = order.toMap();
          map['id'] = order.id;
          return map;
        }).toList();
        if (!mounted) return;
        setState(() {
          _orders = filtered;
          _isLoading = false;
        });
        return;
      }

      final db = await DatabaseHelper.instance.database;
      final restId = DatabaseHelper.currentRestaurantId;

      String query = '''
        SELECT o.*, t.table_number 
        FROM orders o
        LEFT JOIN tables t ON o.table_id = t.id
        WHERE o.restaurant_id = ?
      ''';
      List<dynamic> args = [restId];

      // Search Filter
      final searchVal = _searchController.text.trim();
      if (searchVal.isNotEmpty) {
        query += ''' AND (
          o.id LIKE ? OR 
          o.customer_name LIKE ? OR 
          o.customer_phone LIKE ? OR 
          t.table_number LIKE ?
        )''';
        args.addAll([
          '%$searchVal%',
          '%$searchVal%',
          '%$searchVal%',
          '%$searchVal%',
        ]);
      }

      // Order Type Filter
      if (_selectedOrderType != 'All') {
        query += ' AND o.type = ?';
        args.add(_selectedOrderType);
      }

      // Payment Status Filter
      if (_selectedPaymentStatus != 'All') {
        query += ' AND o.payment_status = ?';
        args.add(_selectedPaymentStatus);
      }

      // Order Status Filter
      if (_selectedOrderStatus != 'All') {
        query += ' AND o.status = ?';
        args.add(_selectedOrderStatus);
      }

      // Date Range Filter
      if (_selectedDateRange != null) {
        String startStr =
            DateFormat('yyyy-MM-dd').format(_selectedDateRange!.start) +
            "T00:00:00";
        String endStr =
            DateFormat('yyyy-MM-dd').format(_selectedDateRange!.end) +
            "T23:59:59";
        query += ' AND o.order_time BETWEEN ? AND ?';
        args.addAll([startStr, endStr]);
      }

      query += ' ORDER BY o.order_time DESC';

      final orders = await db.rawQuery(query, args);

      setState(() {
        _orders = orders;
        _isLoading = false;
      });
    } catch (e) {
      print('Error loading orders: $e');
      setState(() => _isLoading = false);
    }
  }

  Future<List<Map<String, dynamic>>> _getOrderItems(int orderId) async {
    if (await _useBackendApi()) {
      final items = await _orderApiRepository.getOrderItems(orderId);
      return items.map((item) {
        final map = item.toMap();
        map['product_name'] = item.productName;
        return map;
      }).toList();
    }

    final db = await DatabaseHelper.instance.database;
    return await db.rawQuery(
      '''
      SELECT oi.*, p.name as product_name 
      FROM order_items oi
      JOIN products p ON oi.product_id = p.id
      WHERE oi.order_id = ?
    ''',
      [orderId],
    );
  }

  void _showInvoice(Map<String, dynamic> order) async {
    final items = await _getOrderItems(order['id']);
    if (await _useBackendApi()) {
      try {
        final bill = await _orderApiRepository.getBill(order['id'] as int);
        order['invoice_no'] = bill['invoiceNo'];
        order['invoice_issued_at'] = bill['issuedAt'];
        order['order_no'] = bill['orderNo'];
        order['subtotal'] = bill['subtotal'];
        order['tax_amount'] = bill['taxAmount'];
        order['discount_amount'] = bill['discountAmount'];
        order['total_amount'] = bill['total'];
        order['branch_name'] = bill['branchName'];
        order['branch_code'] = bill['branchCode'];
        order['feedbackUrl'] = bill['feedbackUrl'];
        order['table_number'] ??= bill['tableNumber'];
        order['customer_name'] ??= bill['customerName'];
        order['payment_method'] = bill['paymentMethod'] ?? order['payment_method'];
      } catch (error) {
        debugPrint('Could not load invoice details for order ${order['id']}: $error');
      }
    }

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                'Invoice #${order['invoice_no'] ?? order['id']}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color:
                    order['status'] == 'Served' ||
                        order['status'] == 'Completed' ||
                        order['status'] == 'Received'
                    ? Colors.green
                    : Colors.orange,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                order['status'],
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: responsiveDialogContentWidth(context, 400),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Date: ${DateFormat('yyyy-MM-dd hh:mm a').format(DateTime.parse(order['order_time']).toLocal())}',
                ),
                Text('Type: ${order['type']}'),
                if (order['table_number'] != null)
                  Text('Table: ${order['table_number']}'),
                if (order['customer_name'] != null)
                  Text('Customer: ${order['customer_name']}'),
                if (order['customer_phone'] != null)
                  Text('Phone: ${order['customer_phone']}'),
                if (order['order_taker_name'] != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Order Taken By: ${order['order_taker_name']} (ID: ${order['order_taker_id'] ?? "N/A"})',
                  ),
                ],
                if (order['delivered_by_name'] != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Delivered By: ${order['delivered_by_name']} (ID: ${order['delivered_by_id'] ?? "N/A"})',
                  ),
                ],
                if (order['delivery_timestamp'] != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Delivered At: ${DateFormat('yyyy-MM-dd hh:mm a').format(DateTime.parse(order['delivery_timestamp']).toLocal())}',
                  ),
                ],
                const Divider(height: 24),
                const Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Item',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    Text('Qty', style: TextStyle(fontWeight: FontWeight.bold)),
                    SizedBox(width: 16),
                    Text(
                      'Price',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    SizedBox(width: 16),
                    Text(
                      'Total',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ...items
                    .map(
                      (item) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4.0),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(child: Text(item['product_name'])),
                            Text('${item['quantity']}'),
                            const SizedBox(width: 16),
                            Text('₹${item['price']}'),
                            const SizedBox(width: 16),
                            Text(
                              '₹${((item['price'] as num) * (item['quantity'] as num)).toStringAsFixed(2)}',
                            ),
                          ],
                        ),
                      ),
                    )
                    .toList(),
                const Divider(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Total Amount:',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    Text(
                      '₹${order['total_amount']}',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actionsOverflowButtonSpacing: 8,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.pop(context);
              _showOrderHistoryAndKotDialog(order['id']);
            },
            icon: const Icon(Icons.track_changes),
            label: const Text('Track KOT'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
          ),
          ElevatedButton.icon(
            onPressed: () => _printInvoice(order, items),
            icon: const Icon(Icons.print),
            label: const Text('Print'),
          ),
          ElevatedButton.icon(
            onPressed: () => _previewInvoice(order, items),
            icon: const Icon(Icons.preview),
            label: const Text('Preview Invoice'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.blue,
              foregroundColor: Colors.white,
            ),
          ),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.pop(context);
              context.go('/dashboard/pos?orderId=${order['id']}');
            },
            icon: const Icon(Icons.open_in_new),
            label: const Text('Reopen'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Colors.white,
            ),
          ),
          ElevatedButton.icon(
            onPressed: () => _confirmDelete(order['id']),
            icon: const Icon(Icons.delete),
            label: const Text('Delete'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade700,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  void _showOrderHistoryAndKotDialog(int orderId) {
    showDialog(
      context: context,
      builder: (context) {
        List<Map<String, dynamic>> kots = [];
        List<Map<String, dynamic>> logs = [];
        bool loading = true;
        Timer? dialogTimer;

        return StatefulBuilder(
          builder: (context, setDialogState) {
            Future<void> reloadData() async {
              try {
                final db = await DatabaseHelper.instance.database;

                // Fetch KOTs
                final kotMaps = await db.query(
                  'kot',
                  where: 'order_id = ?',
                  whereArgs: [orderId],
                  orderBy: 'created_at DESC',
                );

                List<Map<String, dynamic>> fetchedKots = [];
                for (var kot in kotMaps) {
                  final kotId = kot['id'] as int;
                  final itemMaps = await db.rawQuery(
                    '''
                    SELECT oi.quantity, p.name as product_name, p.prep_time, p.cook_time
                    FROM order_items oi
                    JOIN products p ON oi.product_id = p.id
                    WHERE oi.kot_id = ?
                  ''',
                    [kotId],
                  );

                  fetchedKots.add({...kot, 'items': itemMaps});
                }

                // Fetch Logs
                final logMaps = await db.query(
                  'order_status_logs',
                  where: 'order_id = ?',
                  whereArgs: [orderId],
                  orderBy: 'changed_at DESC',
                );

                if (context.mounted) {
                  setDialogState(() {
                    kots = fetchedKots;
                    logs = logMaps;
                    loading = false;
                  });
                }
              } catch (e) {
                print('Error in dialog reload: $e');
              }
            }

            if (loading) {
              reloadData();
              // Setup periodic refresh inside the dialog
              dialogTimer = Timer.periodic(
                const Duration(seconds: 3),
                (_) => reloadData(),
              );
            }

            return PopScope(
              onPopInvokedWithResult: (didPop, result) {
                if (didPop) {
                  dialogTimer?.cancel();
                }
              },
              child: AlertDialog(
                title: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Order #$orderId - Live History',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    IconButton(
                      icon: const Icon(Icons.refresh, color: AppColors.primary),
                      onPressed: () => reloadData(),
                    ),
                  ],
                ),
                content: loading
                    ? const SizedBox(
                        height: 200,
                        child: Center(child: AppDotsLoader()),
                      )
                    : SizedBox(
                        width: responsiveDialogContentWidth(context, 600),
                        height: responsiveDialogContentHeight(context, 450),
                        child: DefaultTabController(
                          length: 2,
                          child: Column(
                            children: [
                              const TabBar(
                                labelColor: AppColors.primary,
                                unselectedLabelColor: Colors.grey,
                                indicatorColor: AppColors.primary,
                                tabs: [
                                  Tab(
                                    icon: Icon(Icons.restaurant_menu),
                                    text: 'KOT History',
                                  ),
                                  Tab(
                                    icon: Icon(Icons.history_toggle_off),
                                    text: 'Status Timeline',
                                  ),
                                ],
                              ),
                              Expanded(
                                child: TabBarView(
                                  children: [
                                    // Tab 1: KOTs History List
                                    kots.isEmpty
                                        ? const Center(
                                            child: Text(
                                              'No KOTs generated for this order yet.',
                                            ),
                                          )
                                        : ListView.builder(
                                            padding: const EdgeInsets.only(
                                              top: 12,
                                            ),
                                            itemCount: kots.length,
                                            itemBuilder: (context, index) {
                                              final kot = kots[index];
                                              final status =
                                                  kot['status'] as String? ??
                                                  'Pending';
                                              final kotItems =
                                                  kot['items']
                                                      as List<
                                                        Map<String, dynamic>
                                                      >? ??
                                                  [];

                                              return Card(
                                                margin: const EdgeInsets.only(
                                                  bottom: 12,
                                                ),
                                                child: ExpansionTile(
                                                  title: Row(
                                                    mainAxisAlignment:
                                                        MainAxisAlignment
                                                            .spaceBetween,
                                                    children: [
                                                      Text(
                                                        'KOT #${kot['id']} (${kot['kot_number'] ?? ''})',
                                                        style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.bold,
                                                        ),
                                                      ),
                                                      Container(
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 8,
                                                              vertical: 4,
                                                            ),
                                                        decoration: BoxDecoration(
                                                          color:
                                                              status == 'Served'
                                                              ? Colors
                                                                    .green
                                                                    .shade50
                                                              : (status ==
                                                                        'Ready'
                                                                    ? Colors
                                                                          .blue
                                                                          .shade50
                                                                    : Colors
                                                                          .orange
                                                                          .shade50),
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                8,
                                                              ),
                                                        ),
                                                        child: Text(
                                                          status,
                                                          style: TextStyle(
                                                            fontSize: 11,
                                                            fontWeight:
                                                                FontWeight.bold,
                                                            color:
                                                                status ==
                                                                    'Served'
                                                                ? Colors.green
                                                                : (status ==
                                                                          'Ready'
                                                                      ? Colors
                                                                            .blue
                                                                      : Colors
                                                                            .orange),
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                  subtitle: Text(
                                                    'Chef: ${kot['chef_name'] ?? 'Unassigned'} • Est: ${kot['estimated_time'] ?? 15} mins' +
                                                        (kot['delay_reason'] !=
                                                                null
                                                            ? '\nDelay: ${kot['delay_reason']}'
                                                            : ''),
                                                    style: const TextStyle(
                                                      fontSize: 12,
                                                      color: Colors.grey,
                                                    ),
                                                  ),
                                                  children: [
                                                    Padding(
                                                      padding:
                                                          const EdgeInsets.all(
                                                            12.0,
                                                          ),
                                                      child: Column(
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        children: [
                                                          const Text(
                                                            'Items in KOT:',
                                                            style: TextStyle(
                                                              fontWeight:
                                                                  FontWeight
                                                                      .bold,
                                                              fontSize: 12,
                                                            ),
                                                          ),
                                                          const SizedBox(
                                                            height: 6,
                                                          ),
                                                          ...kotItems.map(
                                                            (item) => Padding(
                                                              padding:
                                                                  const EdgeInsets.symmetric(
                                                                    vertical:
                                                                        2.0,
                                                                  ),
                                                              child: Row(
                                                                mainAxisAlignment:
                                                                    MainAxisAlignment
                                                                        .spaceBetween,
                                                                children: [
                                                                  Text(
                                                                    '${item['quantity']}x ${item['product_name']}',
                                                                    style: const TextStyle(
                                                                      fontSize:
                                                                          13,
                                                                    ),
                                                                  ),
                                                                  Text(
                                                                    '${(item['prep_time'] ?? 5) + (item['cook_time'] ?? 10)} min',
                                                                    style: const TextStyle(
                                                                      color: Colors
                                                                          .grey,
                                                                      fontSize:
                                                                          12,
                                                                    ),
                                                                  ),
                                                                ],
                                                              ),
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              );
                                            },
                                          ),

                                    // Tab 2: Logs stepper
                                    logs.isEmpty
                                        ? const Center(
                                            child: Text(
                                              'No status transitions logged yet.',
                                            ),
                                          )
                                        : ListView.builder(
                                            padding: const EdgeInsets.only(
                                              top: 12,
                                            ),
                                            itemCount: logs.length,
                                            itemBuilder: (context, index) {
                                              final log = logs[index];
                                              final timeStr =
                                                  log['changed_at']
                                                      as String? ??
                                                  '';
                                              final time =
                                                  DateTime.tryParse(timeStr)
                                                      ?.toLocal() ??
                                                  DateTime.now();

                                              return Padding(
                                                padding: const EdgeInsets.only(
                                                  bottom: 12.0,
                                                ),
                                                child: Row(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    const Padding(
                                                      padding: EdgeInsets.only(
                                                        top: 4.0,
                                                      ),
                                                      child: Icon(
                                                        Icons.circle,
                                                        size: 12,
                                                        color:
                                                            AppColors.primary,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 12),
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        children: [
                                                          Row(
                                                            mainAxisAlignment:
                                                                MainAxisAlignment
                                                                    .spaceBetween,
                                                            children: [
                                                              Text(
                                                                'Status: ${log['status']}',
                                                                style: const TextStyle(
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .bold,
                                                                  fontSize: 13,
                                                                ),
                                                              ),
                                                              Text(
                                                                DateFormat(
                                                                  'hh:mm a',
                                                                ).format(time),
                                                                style: const TextStyle(
                                                                  color: Colors
                                                                      .grey,
                                                                  fontSize: 11,
                                                                ),
                                                              ),
                                                            ],
                                                          ),
                                                          Text(
                                                            'By: ${log['changed_by'] ?? 'System'}',
                                                            style:
                                                                const TextStyle(
                                                                  fontSize: 11,
                                                                  color: Colors
                                                                      .blueGrey,
                                                                ),
                                                          ),
                                                          if (log['notes'] !=
                                                                  null &&
                                                              log['notes']
                                                                  .toString()
                                                                  .isNotEmpty)
                                                            Text(
                                                              'Notes: ${log['notes']}',
                                                              style: TextStyle(
                                                                fontSize: 12,
                                                                color: Colors
                                                                    .grey
                                                                    .shade700,
                                                                fontStyle:
                                                                    FontStyle
                                                                        .italic,
                                                              ),
                                                            ),
                                                        ],
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              );
                                            },
                                          ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                actions: [
                  TextButton(
                    onPressed: () {
                      dialogTimer?.cancel();
                      Navigator.pop(context);
                    },
                    child: const Text('Close'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _printInvoice(
    Map<String, dynamic> order,
    List<Map<String, dynamic>> items,
  ) async {
    final pdf = await _generatePdfDocument(order, items);
    await Printing.layoutPdf(
      format: _receiptPageFormat(items.length),
      onLayout: (PdfPageFormat format) async => pdf.save(),
    );
  }

  // roll80 has an infinite height. MultiPage needs a finite height, so size an
  // 80 mm receipt page from the number of item rows.
  PdfPageFormat _receiptPageFormat(int itemCount) => PdfPageFormat(
    80 * PdfPageFormat.mm,
    460 + itemCount * 24,
    marginAll: 5 * PdfPageFormat.mm,
  );

  void _previewInvoice(
    Map<String, dynamic> order,
    List<Map<String, dynamic>> items,
  ) {
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(
        builder: (context) => PdfPreviewScreen(
          title: 'Invoice #${order['invoice_no'] ?? order['id']}',
          pageFormat: _receiptPageFormat(items.length),
          buildPdf: (format) async {
            final pdf = await _generatePdfDocument(order, items);
            return pdf.save();
          },
        ),
      ),
    );
  }

  Future<pw.Document> _generatePdfDocument(
    Map<String, dynamic> order,
    List<Map<String, dynamic>> items,
  ) async {
    final pdf = pw.Document();
    final pageFormat = _receiptPageFormat(items.length);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: pageFormat,
        margin: const pw.EdgeInsets.symmetric(horizontal: 18, vertical: 20),
        build: (pw.Context context) {
          return <pw.Widget>[
              if (order['branch_name'] != null)
                pw.Center(
                  child: pw.Text(
                    order['branch_name'].toString(),
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
                  ),
                ),
              if (order['branch_code'] != null)
                pw.Center(child: pw.Text(order['branch_code'].toString(), style: const pw.TextStyle(fontSize: 8))),
              pw.SizedBox(height: 8),
              pw.Center(
                child: pw.Text(
                  'TAX INVOICE',
                  style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
                ),
              ),
              pw.Divider(),
              pw.Text('Invoice: ${order['invoice_no'] ?? order['id']}'),
              pw.Text('Order: ${order['order_no'] ?? order['id']}'),
              pw.Text('Date: ${order['invoice_issued_at'] ?? order['order_time']}'),
              pw.Text('Type: ${order['type']}'),
              if (order['table_number'] != null) pw.Text('Table: ${order['table_number']}'),
              if (order['customer_name'] != null) pw.Text('Customer: ${order['customer_name']}'),
              pw.SizedBox(height: 8),
              pw.Table.fromTextArray(
                headers: ['Item', 'Qty', 'Amount'],
                data: items
                    .map(
                      (item) => [
                        item['product_name'],
                        item['quantity'].toString(),
                        'Rs. ${(item['price'] * item['quantity']).toStringAsFixed(2)}',
                      ],
                    )
                    .toList(),
                headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
                cellStyle: const pw.TextStyle(fontSize: 8),
                cellPadding: const pw.EdgeInsets.symmetric(vertical: 4, horizontal: 2),
              ),
              pw.Divider(),
              if (order['subtotal'] != null) _receiptTotal('Subtotal', order['subtotal']),
              if (order['discount_amount'] != null && (order['discount_amount'] as num) > 0)
                _receiptTotal('Discount', '-Rs. ${order['discount_amount']}'),
              if (order['tax_amount'] != null) _receiptTotal('Tax', order['tax_amount']),
              _receiptTotal('TOTAL', order['total_amount'], bold: true),
              pw.SizedBox(height: 8),
              pw.Text('Payment: ${order['payment_method'] ?? order['payment_status'] ?? 'UNPAID'}'),
              pw.SizedBox(height: 12),
              pw.Center(child: pw.Text('Thank you. Please visit again!', textAlign: pw.TextAlign.center)),
              if ((order['feedbackUrl']?.toString() ?? '').isNotEmpty) ...[
                pw.SizedBox(height: 10),
                pw.Center(child: pw.Text('Rate your visit', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold))),
                pw.SizedBox(height: 5),
                pw.Center(child: pw.BarcodeWidget(
                  barcode: pw.Barcode.qrCode(),
                  data: order['feedbackUrl'].toString(),
                  width: 72,
                  height: 72,
                )),
              ],
          ];
        },
      ),
    );

    return pdf;
  }

  pw.Widget _receiptTotal(String label, dynamic amount, {bool bold = false}) {
    final style = pw.TextStyle(fontSize: bold ? 11 : 8, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal);
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: style),
          pw.Text(amount is num ? 'Rs. ${amount.toStringAsFixed(2)}' : amount.toString(), style: style),
        ],
      ),
    );
  }

  Future<void> _processPayment(int orderId, String method) async {
    if (await _useBackendApi()) {
      await _orderApiRepository.recordPayment(orderId, method);
      await _loadOrders();
      return;
    }

    final db = await DatabaseHelper.instance.database;
    await db.update(
      'orders',
      {'payment_status': 'Paid', 'payment_method': method, 'status': 'Paid'},
      where: 'id = ?',
      whereArgs: [orderId],
    );

    // Log payment to payments table
    final orderMaps = await db.query(
      'orders',
      columns: ['total_amount'],
      where: 'id = ?',
      whereArgs: [orderId],
    );
    if (orderMaps.isNotEmpty) {
      await db.insert('payments', {
        'order_id': orderId,
        'amount': orderMaps.first['total_amount'],
        'payment_mode': method,
        'payment_time': DateTime.now().toIso8601String(),
      });
    }

    // Automatically release table to Available once bill is fully paid
    await _tableRepository.syncTableStatusForOrder(orderId);

    _loadOrders(); // Refresh list
  }

  Future<bool> _useBackendApi() async {
    return ApiMode.useBackendApi();
  }

  bool _matchesOnlineFilters(OrderModel order) {
    final search = _searchController.text.trim().toLowerCase();
    final matchesSearch =
        search.isEmpty ||
        '${order.id}'.contains(search) ||
        (order.customerName?.toLowerCase().contains(search) ?? false) ||
        (order.customerPhone?.contains(search) ?? false);
    final matchesType =
        _selectedOrderType == 'All' || order.type == _selectedOrderType;
    final matchesPayment =
        _selectedPaymentStatus == 'All' ||
        order.paymentStatus == _selectedPaymentStatus;
    final matchesStatus =
        _selectedOrderStatus == 'All' || order.status == _selectedOrderStatus;
    final date = DateTime.tryParse(order.orderTime)?.toLocal();
    final rangeStart = _selectedDateRange == null
        ? null
        : DateTime(
            _selectedDateRange!.start.year,
            _selectedDateRange!.start.month,
            _selectedDateRange!.start.day,
          );
    final rangeEndExclusive = _selectedDateRange == null
        ? null
        : DateTime(
            _selectedDateRange!.end.year,
            _selectedDateRange!.end.month,
            _selectedDateRange!.end.day + 1,
          );
    final matchesDate =
        _selectedDateRange == null ||
        date == null ||
        (!date.isBefore(rangeStart!) && date.isBefore(rangeEndExclusive!));
    return matchesSearch &&
        matchesType &&
        matchesPayment &&
        matchesStatus &&
        matchesDate;
  }

  void _showPaymentSelectionDialog(Map<String, dynamic> order) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Pay Bill Amount - Order #${order['id']}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Amount to Pay: ₹${order['total_amount']}',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              icon: const Icon(Icons.money),
              label: const Text('Pay via Cash'),
              onPressed: () {
                Navigator.pop(context);
                _processPayment(order['id'], 'Cash');
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
            const SizedBox(height: 8),
            ElevatedButton.icon(
              icon: const Icon(Icons.qr_code),
              label: const Text('Pay via UPI'),
              onPressed: () {
                Navigator.pop(context);
                _processPayment(order['id'], 'UPI');
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.blue,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
            const SizedBox(height: 8),
            ElevatedButton.icon(
              icon: const Icon(Icons.credit_card),
              label: const Text('Pay via Card'),
              onPressed: () {
                Navigator.pop(context);
                _processPayment(order['id'], 'Card');
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
            const SizedBox(height: 8),
            ElevatedButton.icon(
              icon: const Icon(Icons.account_balance_wallet),
              label: const Text('Pay via Wallet'),
              onPressed: () {
                Navigator.pop(context);
                _processPayment(order['id'], 'Wallet');
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.purple,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.call_split),
              label: const Text('Split Payment'),
              onPressed: () {
                Navigator.pop(context);
                _showSplitPaymentDialog(order);
              },
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  void _showSplitPaymentDialog(Map<String, dynamic> order) {
    final cashController = TextEditingController();
    final upiController = TextEditingController();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Split Payment for #${order['id']}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Total Amount: ₹${order['total_amount']}'),
            const SizedBox(height: 8),
            TextField(
              controller: cashController,
              decoration: const InputDecoration(labelText: 'Cash Amount'),
              keyboardType: TextInputType.number,
            ),
            TextField(
              controller: upiController,
              decoration: const InputDecoration(labelText: 'UPI Amount'),
              keyboardType: TextInputType.number,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              final cash = double.tryParse(cashController.text) ?? 0;
              final upi = double.tryParse(upiController.text) ?? 0;
              if (cash + upi == order['total_amount']) {
                final db = await DatabaseHelper.instance.database;
                await db.update(
                  'orders',
                  {
                    'payment_status': 'Paid',
                    'payment_method': 'Split (Cash: $cash, UPI: $upi)',
                    'status': 'Paid',
                  },
                  where: 'id = ?',
                  whereArgs: [order['id']],
                );

                // Log payment to payments table
                await db.insert('payments', {
                  'order_id': order['id'],
                  'amount': order['total_amount'],
                  'payment_mode': 'Split (Cash: $cash, UPI: $upi)',
                  'payment_time': DateTime.now().toIso8601String(),
                });

                // Automatically release table to Available once bill is fully paid
                await _tableRepository.syncTableStatusForOrder(
                  order['id'] as int,
                );

                Navigator.pop(context);
                _loadOrders();
              } else {}
            },
            child: const Text('Pay'),
          ),
        ],
      ),
    );
  }

  void _confirmDelete(int orderId) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm Delete'),
        content: Text('Are you sure you want to delete order #$orderId?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(context); // Close confirm dialog
              Navigator.pop(context); // Close invoice dialog
              await _deleteOrder(orderId);
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteOrder(int orderId) async {
    try {
      final db = await DatabaseHelper.instance.database;
      await db.delete(
        'order_items',
        where: 'order_id = ?',
        whereArgs: [orderId],
      );
      await db.delete('orders', where: 'id = ?', whereArgs: [orderId]);
      await db.delete('payments', where: 'order_id = ?', whereArgs: [orderId]);

      _loadOrders(); // Refresh list
    } catch (e) {}
  }

  @override
  Widget build(BuildContext context) {
    final isCompactLandscape = MediaQuery.sizeOf(context).height < 450;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: isCompactLandscape ? 40 : kToolbarHeight,
        title: const Text('Order History Logs'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _loadOrders),
        ],
      ),
      body: Column(
        children: [
          // Dynamic Filters Dashboard Section
          Padding(
            padding: EdgeInsets.all(isCompactLandscape ? 8 : 16),
            child: Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: Colors.grey.shade200),
              ),
              child: Padding(
                padding: EdgeInsets.all(isCompactLandscape ? 8 : 16),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isMobile =
                        constraints.maxWidth < 600 && !isCompactLandscape;

                    final searchBar = TextField(
                      controller: _searchController,
                      decoration: InputDecoration(
                        hintText:
                            'Search by Order #, Customer, Phone, or Table...',
                        prefixIcon: const Icon(Icons.search),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onChanged: (_) => _loadOrders(),
                    );

                    final dateButton = ElevatedButton.icon(
                      icon: const Icon(Icons.date_range),
                      label: Text(
                        _selectedDateRange == null
                            ? 'Filter Date'
                            : '${DateFormat('MMM dd').format(_selectedDateRange!.start)} - ${DateFormat('MMM dd').format(_selectedDateRange!.end)}',
                      ),
                      style: ElevatedButton.styleFrom(
                        padding: EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: isCompactLandscape ? 8 : 16,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () async {
                        final picked = await showDateRangePicker(
                          context: context,
                          firstDate: DateTime(2020),
                          lastDate: DateTime.now().add(const Duration(days: 1)),
                          initialDateRange: _selectedDateRange,
                        );
                        if (picked != null) {
                          setState(() => _selectedDateRange = picked);
                          _loadOrders();
                        }
                      },
                    );

                    final dropdownType = DropdownButtonFormField<String>(
                      value: _selectedOrderType,
                      decoration: const InputDecoration(
                        labelText: 'Order Type',
                        border: InputBorder.none,
                      ),
                      items:
                          ['All', 'Dine-in', 'Takeaway', 'Parcel', 'Delivery']
                              .map(
                                (t) =>
                                    DropdownMenuItem(value: t, child: Text(t)),
                              )
                              .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setState(() => _selectedOrderType = val);
                          _loadOrders();
                        }
                      },
                    );

                    final dropdownStatus = DropdownButtonFormField<String>(
                      value: _selectedOrderStatus,
                      decoration: const InputDecoration(
                        labelText: 'Order Status',
                        border: InputBorder.none,
                      ),
                      items:
                          [
                                'All',
                                'Received',
                                'Preparing',
                                'Ready',
                                'Served',
                                'Completed',
                                'Held',
                              ]
                              .map(
                                (t) =>
                                    DropdownMenuItem(value: t, child: Text(t)),
                              )
                              .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setState(() => _selectedOrderStatus = val);
                          _loadOrders();
                        }
                      },
                    );

                    final dropdownPayment = DropdownButtonFormField<String>(
                      value: _selectedPaymentStatus,
                      decoration: const InputDecoration(
                        labelText: 'Payment Status',
                        border: InputBorder.none,
                      ),
                      items: ['All', 'Paid', 'Unpaid']
                          .map(
                            (t) => DropdownMenuItem(value: t, child: Text(t)),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setState(() => _selectedPaymentStatus = val);
                          _loadOrders();
                        }
                      },
                    );

                    if (isMobile) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          searchBar,
                          const SizedBox(height: 12),
                          SizedBox(width: double.infinity, child: dateButton),
                          const SizedBox(height: 12),
                          dropdownType,
                          const SizedBox(height: 8),
                          dropdownStatus,
                          const SizedBox(height: 8),
                          dropdownPayment,
                        ],
                      );
                    }

                    return Column(
                      children: [
                        Row(
                          children: [
                            Expanded(flex: 2, child: searchBar),
                            const SizedBox(width: 16),
                            dateButton,
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (isCompactLandscape)
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              SizedBox(
                                width: (constraints.maxWidth - 8) / 2,
                                child: dropdownType,
                              ),
                              SizedBox(
                                width: (constraints.maxWidth - 8) / 2,
                                child: dropdownStatus,
                              ),
                              SizedBox(
                                width: (constraints.maxWidth - 8) / 2,
                                child: dropdownPayment,
                              ),
                            ],
                          )
                        else
                          Row(
                            children: [
                              Expanded(child: dropdownType),
                              const SizedBox(width: 16),
                              Expanded(child: dropdownStatus),
                              const SizedBox(width: 16),
                              Expanded(child: dropdownPayment),
                            ],
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),

          // Orders List
          Expanded(
            child: _isLoading
                ? const AppPageSkeleton(type: AppSkeletonType.list)
                : _orders.isEmpty
                ? const Center(child: Text('No orders found matching filters.'))
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: _orders.length,
                    itemBuilder: (context, index) {
                      final order = _orders[index];
                      final date = DateTime.parse(order['order_time']).toLocal();
                      final isCompleted =
                          order['status'] == 'Served' ||
                          order['status'] == 'Completed' ||
                          order['status'] == 'Received';

                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(color: Colors.grey.shade200),
                        ),
                        child: Column(
                          children: [
                            ListTile(
                              leading: CircleAvatar(
                                backgroundColor: AppColors.primary.withAlpha(
                                  25,
                                ),
                                child: const Icon(
                                  Icons.receipt,
                                  color: AppColors.primary,
                                ),
                              ),
                              title: Text(
                                'Order #${order['id']} - ₹${order['total_amount']}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              subtitle: Text(
                                '${DateFormat('yyyy-MM-dd hh:mm a').format(date)} | Type: ${order['type']}'
                                '${order['table_number'] != null ? " | Table: ${order['table_number']}" : ""}'
                                '${order['customer_name'] != null ? " | Name: ${order['customer_name']}" : ""}',
                              ),
                              trailing: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: isCompleted
                                      ? Colors.green.withAlpha(25)
                                      : Colors.orange.withAlpha(25),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  order['status'],
                                  style: TextStyle(
                                    color: isCompleted
                                        ? Colors.green
                                        : Colors.orange,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              onTap: () => _showInvoice(order),
                            ),
                            if (order['status'] == 'Held' ||
                                order['status'] == 'Ready')
                              Padding(
                                padding: const EdgeInsets.only(
                                  bottom: 12,
                                  left: 16,
                                  right: 16,
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    TextButton.icon(
                                      icon: const Icon(Icons.edit_note),
                                      label: const Text('Reopen & Edit'),
                                      onPressed: () {
                                        context.go(
                                          '/dashboard/pos?orderId=${order['id']}&tableId=${order['table_id'] ?? ""}',
                                        );
                                      },
                                    ),
                                    const SizedBox(width: 8),
                                    ElevatedButton.icon(
                                      icon: const Icon(Icons.payment),
                                      label: const Text('Proceed to Checkout'),
                                      onPressed: () {
                                        context.go(
                                          '/dashboard/pos?orderId=${order['id']}&tableId=${order['table_id'] ?? ""}',
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            if (order['status'] == 'Served' ||
                                order['status'] == 'Completed' ||
                                order['status'] == 'Received' ||
                                order['status'] == 'Paid')
                              Padding(
                                padding: const EdgeInsets.only(
                                  bottom: 12,
                                  left: 16,
                                  right: 16,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Divider(),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            'Payment Status: ${order['payment_status'] ?? 'Unpaid'}' +
                                                (order['payment_method'] != null
                                                    ? ' (${order['payment_method']})'
                                                    : ''),
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              color:
                                                  order['payment_status'] ==
                                                      'Paid'
                                                  ? Colors.green
                                                  : Colors.red,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Wrap(
                                          spacing: 8,
                                          children: [
                                            if (order['payment_status'] !=
                                                'Paid')
                                              ElevatedButton.icon(
                                                icon: const Icon(Icons.payment),
                                                label: const Text(
                                                  'Pay Bill Amount',
                                                ),
                                                onPressed: () =>
                                                    _showPaymentSelectionDialog(
                                                      order,
                                                    ),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor:
                                                      AppColors.primary,
                                                  foregroundColor: Colors.white,
                                                ),
                                              )
                                            else
                                              TextButton.icon(
                                                icon: const Icon(
                                                  Icons.print_outlined,
                                                ),
                                                label: const Text(
                                                  'Reprint Invoice',
                                                ),
                                                onPressed: () =>
                                                    _showInvoice(order),
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
