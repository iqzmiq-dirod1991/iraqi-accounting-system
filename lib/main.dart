import 'package:flutter/material.dart';

void main() => runApp(const AccountingApp());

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
    _Module('المواد', Icons.inventory_2, 'الأصناف والأسعار والباركود'),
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
      appBar: AppBar(
        title: const Text('نظام المحاسبة والإدارة'),
        centerTitle: true,
      ),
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
                          Text('مرحباً بك في نظام إدارة المبيعات والمخازن والمحاسبة.'),
                          SizedBox(height: 8),
                          Text('الإصدار التأسيسي — البيانات والعمليات المالية لم تُفعّل بعد.',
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
                          onTap: () => ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('قسم ${module.title} قيد التطوير')),
                          ),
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

class _Module {
  final String title;
  final IconData icon;
  final String subtitle;
  const _Module(this.title, this.icon, this.subtitle);
}
