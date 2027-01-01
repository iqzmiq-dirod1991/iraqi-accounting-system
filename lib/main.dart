import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  await LocalStore.instance.database;
  runApp(const AccountingApp());
}

class LocalStore {
  LocalStore._();
  static final instance = LocalStore._();
  Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    final folder = await getDatabasesPath();
    _database = await openDatabase(
      p.join(folder, 'iraqi_accounting.db'),
      version: 3,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE items (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            code TEXT NOT NULL DEFAULT '',
            unit TEXT NOT NULL DEFAULT 'قطعة',
            purchase_price REAL NOT NULL DEFAULT 0,
            sale_price REAL NOT NULL DEFAULT 0,
            quantity REAL NOT NULL DEFAULT 0,
            created_at TEXT NOT NULL
          )
        ''');
        await db.execute('CREATE TABLE warehouses (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL UNIQUE, location TEXT NOT NULL DEFAULT \'\')');
        await db.execute('CREATE TABLE stock_movements (id INTEGER PRIMARY KEY AUTOINCREMENT, item_id INTEGER NOT NULL, warehouse_id INTEGER NOT NULL, movement_type TEXT NOT NULL, quantity REAL NOT NULL, note TEXT NOT NULL DEFAULT \'\', created_at TEXT NOT NULL, FOREIGN KEY(item_id) REFERENCES items(id), FOREIGN KEY(warehouse_id) REFERENCES warehouses(id))');
        await db.insert('warehouses', {'name': 'المخزن الرئيسي', 'location': ''});
        await _createPurchaseTables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('CREATE TABLE warehouses (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL UNIQUE, location TEXT NOT NULL DEFAULT \'\')');
          await db.execute('CREATE TABLE stock_movements (id INTEGER PRIMARY KEY AUTOINCREMENT, item_id INTEGER NOT NULL, warehouse_id INTEGER NOT NULL, movement_type TEXT NOT NULL, quantity REAL NOT NULL, note TEXT NOT NULL DEFAULT \'\', created_at TEXT NOT NULL, FOREIGN KEY(item_id) REFERENCES items(id), FOREIGN KEY(warehouse_id) REFERENCES warehouses(id))');
          await db.insert('warehouses', {'name': 'المخزن الرئيسي', 'location': ''});
        }
        if (oldVersion < 3) { await _createPurchaseTables(db); }
      },
    );
    return _database!;
  }

  Future<List<Map<String, Object?>>> getItems() async {
    final db = await database;
    return db.query('items', orderBy: 'name COLLATE NOCASE');
  }

  Future<void> saveItem({
    int? id,
    required String name,
    required String code,
    required String unit,
    required double purchasePrice,
    required double salePrice,
    required double quantity,
  }) async {
    final db = await database;
    final values = {
      'name': name.trim(),
      'code': code.trim(),
      'unit': unit.trim().isEmpty ? 'قطعة' : unit.trim(),
      'purchase_price': purchasePrice,
      'sale_price': salePrice,
      'quantity': quantity,
      'created_at': DateTime.now().toIso8601String(),
    };
    if (id == null) {
      await db.insert('items', values);
    } else {
      values.remove('created_at');
      await db.update('items', values, where: 'id = ?', whereArgs: [id]);
    }
  }

  Future<void> deleteItem(int id) async {
    final db = await database;
    final count = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM stock_movements WHERE item_id = ?', [id])) ?? 0;
    if (count > 0) throw Exception('لا يمكن حذف مادة لها حركات مخزنية');
    await db.delete('items', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Map<String, Object?>>> getWarehouses() async {
    final db = await database;
    return db.query('warehouses', orderBy: 'name');
  }

  Future<void> addWarehouse(String name, String location) async {
    final db = await database;
    await db.insert('warehouses', {'name': name.trim(), 'location': location.trim()});
  }

  Future<List<Map<String, Object?>>> getStockMovements() async {
    final db = await database;
    return db.rawQuery('SELECT m.id, m.movement_type, m.quantity, m.note, m.created_at, i.name AS item_name, w.name AS warehouse_name FROM stock_movements m JOIN items i ON i.id = m.item_id JOIN warehouses w ON w.id = m.warehouse_id ORDER BY m.id DESC');
  }

  Future<void> addStockMovement({required int itemId, required int warehouseId, required String type, required double quantity, required String note}) async {
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query('items', columns: ['quantity'], where: 'id = ?', whereArgs: [itemId], limit: 1);
      if (rows.isEmpty) throw Exception('المادة غير موجودة');
      final current = (rows.first['quantity'] as num).toDouble();
      final next = type == 'إدخال' ? current + quantity : current - quantity;
      if (next < 0) throw Exception('الرصيد غير كافٍ لإجراء الإخراج');
      await txn.update('items', {'quantity': next}, where: 'id = ?', whereArgs: [itemId]);
      await txn.insert('stock_movements', {'item_id': itemId, 'warehouse_id': warehouseId, 'movement_type': type, 'quantity': quantity, 'note': note.trim(), 'created_at': DateTime.now().toIso8601String()});
    });
  }
  Future<void> _createPurchaseTables(DatabaseExecutor db) async {
    await db.execute('CREATE TABLE purchase_invoices (id INTEGER PRIMARY KEY AUTOINCREMENT, invoice_no TEXT NOT NULL, supplier TEXT NOT NULL, warehouse_id INTEGER NOT NULL, total REAL NOT NULL, created_at TEXT NOT NULL, FOREIGN KEY(warehouse_id) REFERENCES warehouses(id))');
    await db.execute('CREATE TABLE purchase_lines (id INTEGER PRIMARY KEY AUTOINCREMENT, invoice_id INTEGER NOT NULL, item_id INTEGER NOT NULL, quantity REAL NOT NULL, unit_price REAL NOT NULL, line_total REAL NOT NULL, FOREIGN KEY(invoice_id) REFERENCES purchase_invoices(id), FOREIGN KEY(item_id) REFERENCES items(id))');
  }

  Future<List<Map<String, Object?>>> getPurchaseInvoices() async {
    final db = await database;
    return db.rawQuery('SELECT p.*, w.name AS warehouse_name FROM purchase_invoices p JOIN warehouses w ON w.id = p.warehouse_id ORDER BY p.id DESC');
  }

  Future<void> createPurchaseInvoice({required String invoiceNo, required String supplier, required int warehouseId, required List<Map<String, num>> lines}) async {
    if (lines.isEmpty) throw Exception('الفاتورة لا تحتوي على مواد');
    for (final line in lines) { if ((line['quantity'] ?? 0) <= 0 || (line['unit_price'] ?? -1) < 0) throw Exception('تحقق من الكميات والأسعار'); }
    final db = await database;
    await db.transaction((txn) async {
      var total = 0.0;
      for (final line in lines) { total += line['quantity']!.toDouble() * line['unit_price']!.toDouble(); }
      final now = DateTime.now().toIso8601String();
      final invoiceId = await txn.insert('purchase_invoices', {'invoice_no': invoiceNo.trim(), 'supplier': supplier.trim(), 'warehouse_id': warehouseId, 'total': total, 'created_at': now});
      for (final line in lines) {
        final itemId = line['item_id']!.toInt();
        final quantity = line['quantity']!.toDouble();
        final unitPrice = line['unit_price']!.toDouble();
        final rows = await txn.query('items', columns: ['quantity'], where: 'id = ?', whereArgs: [itemId], limit: 1);
        if (rows.isEmpty) throw Exception('إحدى المواد غير موجودة');
        final lineTotal = quantity * unitPrice;
        await txn.insert('purchase_lines', {'invoice_id': invoiceId, 'item_id': itemId, 'quantity': quantity, 'unit_price': unitPrice, 'line_total': lineTotal});
        final balance = (rows.first['quantity'] as num).toDouble() + quantity;
        await txn.update('items', {'quantity': balance, 'purchase_price': unitPrice}, where: 'id = ?', whereArgs: [itemId]);
        await txn.insert('stock_movements', {'item_id': itemId, 'warehouse_id': warehouseId, 'movement_type': 'إدخال', 'quantity': quantity, 'note': 'فاتورة شراء رقم ${invoiceNo.trim()}', 'created_at': now});
      }
    });
  }
}

class AccountingApp extends StatelessWidget {
  const AccountingApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'نظام المحاسبة والإدارة',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF176B60)),
        fontFamily: 'Arial',
      ),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: DashboardPage(),
      ),
    );
  }
}

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  static const modules = <_Module>[
    _Module('نقطة البيع', Icons.point_of_sale, 'فواتير البيع والتحصيل'),
    _Module('المبيعات', Icons.receipt_long, 'عرض فواتير المبيعات'),
    _Module('المشتريات', Icons.shopping_cart, 'فواتير الشراء والموردون'),
    _Module('المواد', Icons.inventory_2, 'إضافة وتعديل الأصناف'),
    _Module('المخازن', Icons.warehouse, 'إدارة المخازن وحركات المواد'),
    _Module('الحسابات', Icons.account_balance_wallet, 'الزبائن والموردون والأرصدة'),
    _Module('سند قبض', Icons.call_received, 'تسجيل المقبوضات'),
    _Module('سند دفع', Icons.call_made, 'تسجيل المدفوعات'),
    _Module('التقارير', Icons.bar_chart, 'تقارير المبيعات والمخزون'),
    _Module('الإعدادات', Icons.settings, 'إعدادات النظام والنسخ الاحتياطي'),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('نظام المحاسبة والإدارة'), centerTitle: true),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth >= 1000 ? 4 : constraints.maxWidth >= 600 ? 3 : 2;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1200),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: const [
                          Text('لوحة التحكم', style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
                          SizedBox(height: 8),
                          Text('نظام محاسبي محلي يعمل دون الحاجة إلى الإنترنت.'),
                          SizedBox(height: 8),
                          Text('إدارة المواد مفعّلة حالياً، وبقية الأقسام قيد التطوير.',
                              style: TextStyle(color: Colors.deepOrange)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: modules.length,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      childAspectRatio: 1.35,
                    ),
                    itemBuilder: (context, index) {
                      final module = modules[index];
                      return Card(
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () {
                            if (module.title == 'المشتريات') { Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PurchasesPage())); } else if (module.title == 'المواد' || module.title == 'المخازن') {
                              Navigator.of(context).push(MaterialPageRoute(
                                builder: (_) => module.title == 'المواد' ? const ItemsPage() : const WarehousesPage(),
                              ));
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('قسم ${module.title} قيد التطوير')),
                              );
                            }
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(module.icon, size: 32, color: Theme.of(context).colorScheme.primary),
                                const SizedBox(height: 8),
                                Text(module.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                                const SizedBox(height: 4),
                                Text(module.subtitle, textAlign: TextAlign.center,
                                    style: Theme.of(context).textTheme.bodySmall),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PurchaseDraftRow {
  _PurchaseDraftRow(this.itemId, String initialPrice) : price = TextEditingController(text: initialPrice);
  int itemId;
  final quantity = TextEditingController(text: '1');
  final TextEditingController price;
}

class PurchasesPage extends StatefulWidget {
  const PurchasesPage({super.key});
  @override State<PurchasesPage> createState() => _PurchasesPageState();
}

class _PurchasesPageState extends State<PurchasesPage> {
  late Future<List<Map<String, Object?>>> _invoices;
  @override void initState() { super.initState(); _refresh(); }
  void _refresh() { _invoices = LocalStore.instance.getPurchaseInvoices(); }

  Future<void> _newInvoice() async {
    final items = await LocalStore.instance.getItems();
    final warehouses = await LocalStore.instance.getWarehouses();
    if (!mounted) return;
    if (items.isEmpty || warehouses.isEmpty) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('أضف مادة ومخزناً أولاً'))); return; }
    final form = GlobalKey<FormState>();
    final no = TextEditingController();
    final supplier = TextEditingController();
    int warehouseId = warehouses.first['id'] as int;
    final rows = <_PurchaseDraftRow>[ _PurchaseDraftRow(items.first['id'] as int, (items.first['purchase_price'] as num).toString()) ];
    final ok = await showDialog<bool>(context: context, builder: (context) => StatefulBuilder(builder: (context, setD) => AlertDialog(
      title: const Text('فاتورة شراء جديدة'),
      content: SizedBox(width: 520, child: Form(key: form, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextFormField(controller: no, decoration: const InputDecoration(labelText: 'رقم الفاتورة'), validator: (v) => v == null || v.trim().isEmpty ? 'أدخل رقم الفاتورة' : null),
        TextFormField(controller: supplier, decoration: const InputDecoration(labelText: 'اسم المورد'), validator: (v) => v == null || v.trim().isEmpty ? 'أدخل اسم المورد' : null),
        DropdownButtonFormField<int>(value: warehouseId, decoration: const InputDecoration(labelText: 'المخزن'), items: warehouses.map((w) => DropdownMenuItem<int>(value: w['id'] as int, child: Text(w['name'] as String))).toList(), onChanged: (v) => setD(() => warehouseId = v!)),
        const SizedBox(height: 12),
        ...rows.asMap().entries.map((entry) {
          final index = entry.key; final row = entry.value;
          return Card(margin: const EdgeInsets.only(bottom: 8), child: Padding(padding: const EdgeInsets.all(8), child: Column(children: [
            Row(children: [Text('المادة ${index + 1}', style: const TextStyle(fontWeight: FontWeight.bold)), const Spacer(), if (rows.length > 1) IconButton(onPressed: () => setD(() { rows.removeAt(index); }), icon: const Icon(Icons.close))]),
            DropdownButtonFormField<int>(value: row.itemId, decoration: const InputDecoration(labelText: 'المادة'), items: items.map((i) => DropdownMenuItem<int>(value: i['id'] as int, child: Text(i['name'] as String))).toList(), onChanged: (v) => setD(() { row.itemId = v!; final selected = items.firstWhere((e) => e['id'] == v); row.price.text = (selected['purchase_price'] as num).toString(); })),
            Row(children: [Expanded(child: TextFormField(controller: row.quantity, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'الكمية'), validator: (v) { final n = double.tryParse((v ?? '').trim()); return n == null || n <= 0 ? 'كمية غير صحيحة' : null; })), const SizedBox(width: 8), Expanded(child: TextFormField(controller: row.price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'سعر الوحدة'), validator: (v) { final n = double.tryParse((v ?? '').trim()); return n == null || n < 0 ? 'سعر غير صحيح' : null; }))]),
          ])));
        }),
        Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: () => setD(() => rows.add(_PurchaseDraftRow(items.first['id'] as int, (items.first['purchase_price'] as num).toString()))), icon: const Icon(Icons.add), label: const Text('إضافة مادة أخرى'))),
      ])))),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')), FilledButton(onPressed: () { if (form.currentState!.validate()) Navigator.pop(context, true); }, child: const Text('اعتماد الفاتورة'))],
    )));
    if (ok == true) {
      try {
        final lines = rows.map((r) => <String, num>{'item_id': r.itemId, 'quantity': double.parse(r.quantity.text.trim()), 'unit_price': double.parse(r.price.text.trim())}).toList();
        await LocalStore.instance.createPurchaseInvoice(invoiceNo: no.text, supplier: supplier.text, warehouseId: warehouseId, lines: lines);
        if (mounted) setState(_refresh);
      } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', '')))); }
    }
    no.dispose(); supplier.dispose(); for (final row in rows) { row.quantity.dispose(); row.price.dispose(); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('فواتير المشتريات')),
    floatingActionButton: FloatingActionButton.extended(onPressed: _newInvoice, icon: const Icon(Icons.add), label: const Text('فاتورة شراء')),
    body: FutureBuilder<List<Map<String, Object?>>>(future: _invoices, builder: (context, s) {
      if (!s.hasData) return const Center(child: CircularProgressIndicator());
      if (s.data!.isEmpty) return const Center(child: Text('لا توجد فواتير شراء مسجلة'));
      return ListView.separated(padding: const EdgeInsets.all(12), itemCount: s.data!.length, separatorBuilder: (_, __) => const SizedBox(height: 6), itemBuilder: (context, index) {
        final inv = s.data![index];
        return Card(child: ListTile(leading: const Icon(Icons.receipt_long), title: Text('فاتورة ${inv['invoice_no']}'), subtitle: Text('المورد: ${inv['supplier']} | المخزن: ${inv['warehouse_name']}\nالتاريخ: ${inv['created_at']}'), isThreeLine: true, trailing: Text('${inv['total']}')));
      });
    }),
  );
}

class ItemsPage extends StatefulWidget {
  const ItemsPage({super.key});

  @override
  State<ItemsPage> createState() => _ItemsPageState();
}

class _ItemsPageState extends State<ItemsPage> {
  late Future<List<Map<String, Object?>>> _items;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() {
    _items = LocalStore.instance.getItems();
  }

  Future<void> _openEditor([Map<String, Object?>? item]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ItemEditor(item: item),
    );
    if (saved == true && mounted) setState(_refresh);
  }

  Future<void> _removeItem(Map<String, Object?> item) async {
    final id = item['id'] as int;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف المادة'),
        content: Text('تأكيد حذف "${item['name']}"؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('حذف')),
        ],
      ),
    );
    if (confirm == true) {
      await LocalStore.instance.deleteItem(id);
      if (mounted) setState(_refresh);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('إدارة المواد والأصناف')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(),
        icon: const Icon(Icons.add),
        label: const Text('إضافة مادة'),
      ),
      body: FutureBuilder<List<Map<String, Object?>>>(
        future: _items,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('تعذر تحميل المواد: ${snapshot.error}'));
          }
          final items = snapshot.data ?? [];
          if (items.isEmpty) {
            return const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.inventory_2_outlined, size: 56, color: Colors.grey),
                  SizedBox(height: 12),
                  Text('لا توجد مواد مسجلة بعد'),
                  Text('اضغط «إضافة مادة» للبدء'),
                ],
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 6),
            itemBuilder: (context, index) {
              final item = items[index];
              return Card(
                child: ListTile(
                  leading: CircleAvatar(child: Text('${index + 1}')),
                  title: Text(item['name'] as String, style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(
                    'الرمز: ${item['code']}  •  الوحدة: ${item['unit']}\n'
                    'شراء: ${item['purchase_price']}  |  بيع: ${item['sale_price']}  |  الرصيد: ${item['quantity']}',
                  ),
                  isThreeLine: true,
                  onTap: () => _openEditor(item),
                  trailing: IconButton(
                    tooltip: 'حذف',
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                    onPressed: () => _removeItem(item),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _ItemEditor extends StatefulWidget {
  const _ItemEditor({this.item});
  final Map<String, Object?>? item;

  @override
  State<_ItemEditor> createState() => _ItemEditorState();
}

class _ItemEditorState extends State<_ItemEditor> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _code;
  late final TextEditingController _unit;
  late final TextEditingController _purchase;
  late final TextEditingController _sale;
  late final TextEditingController _quantity;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final item = widget.item;
    _name = TextEditingController(text: item?['name'] as String? ?? '');
    _code = TextEditingController(text: item?['code'] as String? ?? '');
    _unit = TextEditingController(text: item?['unit'] as String? ?? 'قطعة');
    _purchase = TextEditingController(text: item?['purchase_price']?.toString() ?? '0');
    _sale = TextEditingController(text: item?['sale_price']?.toString() ?? '0');
    _quantity = TextEditingController(text: item?['quantity']?.toString() ?? '0');
  }

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    _unit.dispose();
    _purchase.dispose();
    _sale.dispose();
    _quantity.dispose();
    super.dispose();
  }

  String? _validateNumber(String? value) {
    final number = double.tryParse((value ?? '').trim());
    if (number == null || number < 0) return 'أدخل رقماً صحيحاً غير سالب';
    return null;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    await LocalStore.instance.saveItem(
      id: widget.item?['id'] as int?,
      name: _name.text,
      code: _code.text,
      unit: _unit.text,
      purchasePrice: double.parse(_purchase.text.trim()),
      salePrice: double.parse(_sale.text.trim()),
      quantity: double.parse(_quantity.text.trim()),
    );
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.item == null ? 'إضافة مادة جديدة' : 'تعديل المادة'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'اسم المادة *', border: OutlineInputBorder()),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'اسم المادة مطلوب' : null,
                ),
                const SizedBox(height: 10),
                _field(_code, 'رمز المادة / الباركود'),
                _field(_unit, 'وحدة القياس'),
                _field(_purchase, 'سعر الشراء', numeric: true, validator: _validateNumber),
                _field(_sale, 'سعر البيع', numeric: true, validator: _validateNumber),
                _field(_quantity, 'الرصيد الافتتاحي', numeric: true, validator: _validateNumber),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context, false), child: const Text('إلغاء')),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ'),
        ),
      ],
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    bool numeric = false,
    String? Function(String?)? validator,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: TextFormField(
        controller: controller,
        keyboardType: numeric ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        validator: validator,
      ),
    );
  }
}

class WarehousesPage extends StatefulWidget {
  const WarehousesPage({super.key});
  @override
  State<WarehousesPage> createState() => _WarehousesPageState();
}

class _WarehousesPageState extends State<WarehousesPage> {
  late Future<List<Map<String, Object?>>> _warehouses;
  late Future<List<Map<String, Object?>>> _movements;
  @override
  void initState() { super.initState(); _refresh(); }
  void _refresh() { _warehouses = LocalStore.instance.getWarehouses(); _movements = LocalStore.instance.getStockMovements(); }

  Future<void> _addWarehouse() async {
    final name = TextEditingController();
    final location = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('إضافة مخزن'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, decoration: const InputDecoration(labelText: 'اسم المخزن')),
        TextField(controller: location, decoration: const InputDecoration(labelText: 'الموقع')),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('حفظ'))],
    ));
    if (ok == true && name.text.trim().isNotEmpty) {
      try { await LocalStore.instance.addWarehouse(name.text, location.text); if (mounted) setState(_refresh); }
      on DatabaseException { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اسم المخزن مستخدم مسبقاً'))); }
    }
    name.dispose(); location.dispose();
  }

  Future<void> _newMovement() async {
    final items = await LocalStore.instance.getItems();
    final warehouses = await LocalStore.instance.getWarehouses();
    if (!mounted) return;
    if (items.isEmpty || warehouses.isEmpty) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('أضف مادة ومخزناً أولاً'))); return; }
    final formKey = GlobalKey<FormState>();
    int itemId = items.first['id'] as int;
    int warehouseId = warehouses.first['id'] as int;
    String type = 'إدخال';
    final qty = TextEditingController();
    final note = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (context) => StatefulBuilder(builder: (context, setDialog) => AlertDialog(
      title: const Text('حركة مخزنية جديدة'),
      content: SizedBox(width: 420, child: Form(key: formKey, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<int>(value: itemId, decoration: const InputDecoration(labelText: 'المادة'), items: items.map((e) => DropdownMenuItem<int>(value: e['id'] as int, child: Text(e['name'] as String))).toList(), onChanged: (v) => setDialog(() => itemId = v!)),
        DropdownButtonFormField<int>(value: warehouseId, decoration: const InputDecoration(labelText: 'المخزن'), items: warehouses.map((e) => DropdownMenuItem<int>(value: e['id'] as int, child: Text(e['name'] as String))).toList(), onChanged: (v) => setDialog(() => warehouseId = v!)),
        DropdownButtonFormField<String>(value: type, decoration: const InputDecoration(labelText: 'نوع الحركة'), items: const [DropdownMenuItem(value: 'إدخال', child: Text('إدخال للمخزن')), DropdownMenuItem(value: 'إخراج', child: Text('إخراج من المخزن'))], onChanged: (v) => setDialog(() => type = v!)),
        TextFormField(controller: qty, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'الكمية'), validator: (v) { final n = double.tryParse((v ?? '').trim()); return n == null || n <= 0 ? 'أدخل كمية أكبر من صفر' : null; }),
        TextField(controller: note, decoration: const InputDecoration(labelText: 'ملاحظات')),
      ])))),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')), FilledButton(onPressed: () { if (formKey.currentState!.validate()) Navigator.pop(context, true); }, child: const Text('تسجيل الحركة'))],
    )));
    if (ok == true) {
      try { await LocalStore.instance.addStockMovement(itemId: itemId, warehouseId: warehouseId, type: type, quantity: double.parse(qty.text.trim()), note: note.text); if (mounted) setState(_refresh); }
      catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', '')))); }
    }
    qty.dispose(); note.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('المخازن والحركات المخزنية')),
    floatingActionButton: PopupMenuButton<String>(tooltip: 'إضافة', icon: const Icon(Icons.add), onSelected: (v) => v == 'warehouse' ? _addWarehouse() : _newMovement(), itemBuilder: (_) => const [PopupMenuItem(value: 'warehouse', child: Text('إضافة مخزن')), PopupMenuItem(value: 'movement', child: Text('تسجيل حركة مخزنية'))]),
    body: ListView(padding: const EdgeInsets.all(12), children: [
      const Text('المخازن', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      FutureBuilder<List<Map<String, Object?>>>(future: _warehouses, builder: (context, s) { if (!s.hasData) return const LinearProgressIndicator(); return Column(children: s.data!.map((w) => Card(child: ListTile(leading: const Icon(Icons.warehouse_outlined), title: Text(w['name'] as String), subtitle: Text((w['location'] as String).isEmpty ? 'بدون تحديد موقع' : w['location'] as String)))).toList()); }),
      const SizedBox(height: 18),
      const Text('آخر الحركات المخزنية', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      FutureBuilder<List<Map<String, Object?>>>(future: _movements, builder: (context, s) { if (!s.hasData) return const LinearProgressIndicator(); if (s.data!.isEmpty) return const Padding(padding: EdgeInsets.all(18), child: Text('لا توجد حركات مسجلة بعد')); return Column(children: s.data!.map((m) { final incoming = m['movement_type'] == 'إدخال'; return Card(child: ListTile(leading: Icon(incoming ? Icons.south_west : Icons.north_east, color: incoming ? Colors.green : Colors.red), title: Text('${m['item_name']} — ${m['movement_type']}'), subtitle: Text('المخزن: ${m['warehouse_name']} | الكمية: ${m['quantity']}'))); }).toList()); }),
    ]),
  );
}

class _Module {
  final String title;
  final IconData icon;
  final String subtitle;
  const _Module(this.title, this.icon, this.subtitle);
}
