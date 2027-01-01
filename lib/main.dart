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
      version: 1,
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
    await db.delete('items', where: 'id = ?', whereArgs: [id]);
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
    _Module('المخازن', Icons.warehouse, 'الأرصدة والحركات المخزنية'),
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
                            if (module.title == 'المواد') {
                              Navigator.of(context).push(MaterialPageRoute(
                                builder: (_) => const ItemsPage(),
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

class _Module {
  final String title;
  final IconData icon;
  final String subtitle;
  const _Module(this.title, this.icon, this.subtitle);
}
