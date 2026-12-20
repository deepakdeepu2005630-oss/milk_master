#!/usr/bin/env bash
set -e

# 1. Create Flutter project if not already inside one
if [ ! -f "pubspec.yaml" ]; then
  flutter create milk_master --platforms=android
  cd milk_master
fi

# 2. Install all 12 required packages
flutter pub add \
  sqflite:^2.3.3+1 \
  path:^1.9.0 \
  path_provider:^2.1.4 \
  intl:^0.19.0 \
  nfc_manager:^3.5.0 \
  geolocator:^13.0.1 \
  google_maps_flutter:^2.9.0 \
  url_launcher:^6.3.0 \
  flutter_local_notifications:^18.0.1 \
  timezone:^0.9.4 \
  share_plus:^10.1.2 \
  file_picker:^8.1.4

# 3. Create modular directory structure (ready for Phase-2 Farm/Delivery split)
mkdir -p lib/core/database \
         lib/core/services \
         lib/modules/farm_supply \
         lib/modules/delivery_route \
         lib/modules/admin_billing


# ==============================================================================
# FILE 1/9: lib/core/database/app_database.dart
# ==============================================================================
cat << 'EOF' > lib/core/database/app_database.dart
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

class AppDatabase {
  static final AppDatabase instance = AppDatabase._init();
  static Database? _database;

  AppDatabase._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('milk_master_solo.db');
    return _database!;
  }

  Future<void> closeDatabase() async {
    if (_database != null) {
      await _database!.close();
      _database = null;
    }
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);
    return await openDatabase(path, version: 1, onCreate: _createDB);
  }

  Future<void> _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE buffaloes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tag_number TEXT NOT NULL UNIQUE,
        nfc_uid TEXT,
        name TEXT,
        lactation_stage TEXT,
        next_health_date TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE milk_yield_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        buffalo_id INTEGER,
        log_date TEXT NOT NULL,
        shift TEXT NOT NULL,
        liters REAL NOT NULL,
        home_calf_deduction REAL DEFAULT 0.0
      )
    ''');

    await db.execute('''
      CREATE TABLE fodder_inventory (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        item_name TEXT NOT NULL,
        stock_kg REAL NOT NULL,
        cost_per_kg REAL NOT NULL,
        low_stock_limit_kg REAL NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE daily_farm_expenses (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        expense_date TEXT NOT NULL,
        fodder_id INTEGER,
        qty_used_kg REAL DEFAULT 0.0,
        other_cost_inr REAL DEFAULT 0.0,
        notes TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE customers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        phone TEXT NOT NULL,
        apartment_name TEXT NOT NULL,
        block_name TEXT DEFAULT '',
        floor_no INTEGER DEFAULT 0,
        door_no TEXT NOT NULL,
        lat REAL NOT NULL,
        lng REAL NOT NULL,
        plan_type TEXT NOT NULL,
        rate_per_liter REAL NOT NULL,
        daily_qty REAL NOT NULL,
        billing_day INTEGER NOT NULL,
        pending_glass_bottles INTEGER DEFAULT 0,
        running_balance REAL DEFAULT 0.0,
        is_active INTEGER DEFAULT 1
      )
    ''');

    await db.execute('''
      CREATE TABLE order_overrides (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        customer_id INTEGER NOT NULL,
        start_date TEXT NOT NULL,
        end_date TEXT NOT NULL,
        override_type TEXT NOT NULL,
        extra_qty REAL DEFAULT 0.0
      )
    ''');

    await db.execute('''
      CREATE TABLE delivery_manifest (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        delivery_date TEXT NOT NULL,
        customer_id INTEGER NOT NULL,
        scheduled_qty REAL NOT NULL,
        extra_qty REAL DEFAULT 0.0,
        status TEXT DEFAULT 'PENDING',
        bottles_returned INTEGER DEFAULT 0,
        billed_amount REAL DEFAULT 0.0,
        UNIQUE(delivery_date, customer_id)
      )
    ''');

    await db.execute('''
      CREATE TABLE payments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        customer_id INTEGER NOT NULL,
        payment_date TEXT NOT NULL,
        amount REAL NOT NULL,
        mode TEXT NOT NULL
      )
    ''');

    await _seedStarterData(db);
  }

  Future<void> _seedStarterData(Database db) async {
    await db.insert('buffaloes', {
      'tag_number': 'BUF-01',
      'nfc_uid': '04:A1:22:9C',
      'name': 'Ganga (Murrah)',
      'lactation_stage': 'Peak Milking',
      'next_health_date': '2026-12-28',
    });
    await db.insert('buffaloes', {
      'tag_number': 'BUF-02',
      'nfc_uid': null,
      'name': 'Lakshmi',
      'lactation_stage': 'Mid Milking',
      'next_health_date': '2027-01-05',
    });

    await db.insert('fodder_inventory', {
      'item_name': 'Dry Grass (Paddy Straw)',
      'stock_kg': 450.0,
      'cost_per_kg': 8.5,
      'low_stock_limit_kg': 100.0,
    });
    await db.insert('fodder_inventory', {
      'item_name': 'Green Fodder (Super Napier)',
      'stock_kg': 300.0,
      'cost_per_kg': 3.5,
      'low_stock_limit_kg': 80.0,
    });
    await db.insert('fodder_inventory', {
      'item_name': 'Buffalo Feed Pellets (Daana)',
      'stock_kg': 150.0,
      'cost_per_kg': 28.0,
      'low_stock_limit_kg': 40.0,
    });

    await db.insert('customers', {
      'name': 'Ramesh Rao',
      'phone': '9848012345',
      'apartment_name': 'Greenwood Residency',
      'block_name': 'A',
      'floor_no': 3,
      'door_no': '302',
      'lat': 17.3850,
      'lng': 78.4867,
      'plan_type': 'GLASS',
      'rate_per_liter': 90.0,
      'daily_qty': 1.5,
      'billing_day': 5,
      'pending_glass_bottles': 2,
      'running_balance': 1350.0,
    });
    await db.insert('customers', {
      'name': 'Sneha Reddy',
      'phone': '9848054321',
      'apartment_name': 'Greenwood Residency',
      'block_name': 'A',
      'floor_no': 1,
      'door_no': '104',
      'lat': 17.3850,
      'lng': 78.4867,
      'plan_type': 'PACKET',
      'rate_per_liter': 75.0,
      'daily_qty': 1.0,
      'billing_day': 1,
      'pending_glass_bottles': 0,
      'running_balance': 750.0,
    });
    await db.insert('customers', {
      'name': 'Kiran Kumar',
      'phone': '9848099887',
      'apartment_name': 'Independent House - Lane 4',
      'block_name': '',
      'floor_no': 0,
      'door_no': 'H.No 14-22',
      'lat': 17.3895,
      'lng': 78.4910,
      'plan_type': 'GLASS',
      'rate_per_liter': 90.0,
      'daily_qty': 2.0,
      'billing_day': 10,
      'pending_glass_bottles': 3,
      'running_balance': 1800.0,
    });
  }
}
EOF


# ==============================================================================
# FILE 2/9: lib/core/services/dairy_engine.dart
# ==============================================================================
cat << 'EOF' > lib/core/services/dairy_engine.dart
import 'package:intl/intl.dart';
import 'package:sqflite/sqflite.dart';
import 'package:url_launcher/url_launcher.dart';
import '../database/app_database.dart';

class TomorrowForecast {
  final double glassLiters;
  final double packetLiters;
  final double bufferLiters;
  final double totalRequiredLiters;
  final double sevenDayAvgSupply;
  final int glass1LBottles;
  final int glass500MlBottles;
  final int packet1LCount;
  final int packet500MlCount;
  final List<Map<String, dynamic>> returningCustomers;

  TomorrowForecast({
    required this.glassLiters,
    required this.packetLiters,
    required this.bufferLiters,
    required this.totalRequiredLiters,
    required this.sevenDayAvgSupply,
    required this.glass1LBottles,
    required this.glass500MlBottles,
    required this.packet1LCount,
    required this.packet500MlCount,
    required this.returningCustomers,
  });

  bool get isShortage =>
      totalRequiredLiters > sevenDayAvgSupply && sevenDayAvgSupply > 0;
  double get shortageLiters => totalRequiredLiters - sevenDayAvgSupply;
}

class DairyEngine {
  static const String ownerUpiId = 'yourname@upi'; // Update with your UPI ID

  static Future<Map<String, double>> getProductionCostStats(String dateStr) async {
    final db = await AppDatabase.instance.database;

    final yieldRows = await db.rawQuery('''
      SELECT SUM(liters) as total_yield, SUM(home_calf_deduction) as deductions
      FROM milk_yield_logs WHERE log_date = ?
    ''', [dateStr]);

    final totalYield = (yieldRows.first['total_yield'] as num?)?.toDouble() ?? 0.0;
    final deductions = (yieldRows.first['deductions'] as num?)?.toDouble() ?? 0.0;
    final netSaleable = (totalYield - deductions).clamp(0.0, double.infinity);

    final expRows = await db.rawQuery('''
      SELECT SUM(e.qty_used_kg * f.cost_per_kg) as feed_cost,
             SUM(e.other_cost_inr) as other_cost
      FROM daily_farm_expenses e
      LEFT JOIN fodder_inventory f ON e.fodder_id = f.id
      WHERE e.expense_date = ?
    ''', [dateStr]);

    final feedCost = (expRows.first['feed_cost'] as num?)?.toDouble() ?? 0.0;
    final otherCost = (expRows.first['other_cost'] as num?)?.toDouble() ?? 0.0;
    final totalExpense = feedCost + otherCost;
    final costPerLiter = totalYield > 0 ? (totalExpense / totalYield) : 0.0;

    return {
      'totalYield': totalYield,
      'netSaleable': netSaleable,
      'totalExpense': totalExpense,
      'costPerLiter': costPerLiter,
    };
  }

  static Future<TomorrowForecast> generateTomorrowManifest({
    double bufferLiters = 3.0,
  }) async {
    final db = await AppDatabase.instance.database;
    final now = DateTime.now();
    final todayStr = DateFormat('yyyy-MM-dd').format(now);
    final tomorrow = now.add(const Duration(days: 1));
    final tomorrowStr = DateFormat('yyyy-MM-dd').format(tomorrow);

    final customers = await db.query('customers', where: 'is_active = 1');

    double glassTotal = 0.0;
    double packetTotal = 0.0;
    int g1L = 0, g500 = 0, p1L = 0, p500 = 0;
    final List<Map<String, dynamic>> returningCustomers = [];

    for (final c in customers) {
      final cid = c['id'] as int;
      final plan = c['plan_type'].toString();
      final baseQty = (c['daily_qty'] as num).toDouble();

      final overrides = await db.rawQuery('''
        SELECT * FROM order_overrides
        WHERE customer_id = ? AND start_date <= ? AND end_date >= ?
      ''', [cid, tomorrowStr, tomorrowStr]);

      bool isPaused = false;
      double extraQty = 0.0;

      for (final ov in overrides) {
        if (ov['override_type'] == 'PAUSE') isPaused = true;
        if (ov['override_type'] == 'EXTRA') {
          extraQty += (ov['extra_qty'] as num).toDouble();
        }
      }

      if (isPaused) {
        await db.insert(
          'delivery_manifest',
          {
            'delivery_date': tomorrowStr,
            'customer_id': cid,
            'scheduled_qty': 0.0,
            'extra_qty': 0.0,
            'status': 'PAUSED',
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        continue;
      }

      final endingPauses = await db.rawQuery('''
        SELECT * FROM order_overrides
        WHERE customer_id = ? AND override_type = 'PAUSE' AND end_date = ?
      ''', [cid, todayStr]);

      if (endingPauses.isNotEmpty) {
        returningCustomers.add({
          'override_id': endingPauses.first['id'],
          'customer_id': cid,
          'name': c['name'],
          'phone': c['phone'],
          'apartment_name': c['apartment_name'],
          'door_no': c['door_no'],
          'daily_qty': baseQty,
          'plan_type': plan,
          'resume_date': tomorrowStr,
        });
      }

      final finalQty = baseQty + extraQty;
      final fullLiters = finalQty.floor();
      final hasHalf = (finalQty - fullLiters) >= 0.4;

      if (plan == 'GLASS') {
        glassTotal += finalQty;
        g1L += fullLiters;
        if (hasHalf) g500 += 1;
      } else {
        packetTotal += finalQty;
        p1L += fullLiters;
        if (hasHalf) p500 += 1;
      }

      final existingManifest = await db.query(
        'delivery_manifest',
        where: 'delivery_date = ? AND customer_id = ?',
        whereArgs: [tomorrowStr, cid],
      );

      if (existingManifest.isEmpty) {
        await db.insert('delivery_manifest', {
          'delivery_date': tomorrowStr,
          'customer_id': cid,
          'scheduled_qty': finalQty,
          'extra_qty': 0.0,
          'status': 'PENDING',
        });
      } else if (existingManifest.first['status'] == 'PAUSED' ||
          existingManifest.first['status'] == 'PENDING') {
        await db.update(
          'delivery_manifest',
          {'scheduled_qty': finalQty, 'status': 'PENDING'},
          where: 'id = ?',
          whereArgs: [existingManifest.first['id']],
        );
      }
    }

    final avgRows = await db.rawQuery('''
      SELECT AVG(daily_net) as avg_supply FROM (
        SELECT log_date, SUM(liters - home_calf_deduction) as daily_net
        FROM milk_yield_logs
        GROUP BY log_date
        ORDER BY log_date DESC LIMIT 7
      )
    ''');
    final avgSupply = (avgRows.first['avg_supply'] as num?)?.toDouble() ?? 0.0;

    return TomorrowForecast(
      glassLiters: glassTotal,
      packetLiters: packetTotal,
      bufferLiters: bufferLiters,
      totalRequiredLiters: glassTotal + packetTotal + bufferLiters,
      sevenDayAvgSupply: avgSupply,
      glass1LBottles: g1L,
      glass500MlBottles: g500,
      packet1LCount: p1L,
      packet500MlCount: p500,
      returningCustomers: returningCustomers,
    );
  }

  static Future<void> confirmCustomerReturned(int overrideId) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      'order_overrides',
      {'override_type': 'PAUSE_CONFIRMED'},
      where: 'id = ?',
      whereArgs: [overrideId],
    );
  }

  static Future<void> extendCustomerPause(int overrideId, int extraDays) async {
    final db = await AppDatabase.instance.database;
    final newEnd = DateTime.now().add(Duration(days: extraDays));
    await db.update(
      'order_overrides',
      {
        'override_type': 'PAUSE',
        'end_date': DateFormat('yyyy-MM-dd').format(newEnd),
      },
      where: 'id = ?',
      whereArgs: [overrideId],
    );
  }

  static Future<void> sendWhatsAppMessage({
    required String phone,
    required String message,
  }) async {
    final cleanPhone = phone.replaceAll(RegExp(r'[^0-9]'), '');
    final fullPhone = cleanPhone.startsWith('91') ? cleanPhone : '91$cleanPhone';
    final uri =
        Uri.parse('https://wa.me/$fullPhone?text=${Uri.encodeComponent(message)}');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  static String buildMonthlyBillText(Map<String, dynamic> customer) {
    final name = customer['name'];
    final plan = customer['plan_type'] == 'GLASS' ? 'Glass Bottle' : 'Packet';
    final rate = customer['rate_per_liter'];
    final due = customer['running_balance'];
    final bottles = customer['pending_glass_bottles'];
    final dueDay = customer['billing_day'];

    return '''
Namaste $name,
Your Monthly Milk Bill Summary:
• Plan: $plan (₹$rate/L)
• Billing Cycle Date: ${dueDay}th of month
• Total Payable Balance: ₹$due
• Pending Glass Bottles with you: $bottles

Pay via UPI: $ownerUpiId
Thank you!''';
  }
}
EOF


# ==============================================================================
# FILE 3/9: lib/core/services/notification_service.dart
# ==============================================================================
cat << 'EOF' > lib/core/services/notification_service.dart
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

class NotificationService {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  static const int _dailyReminderId = 930;

  static Future<void> init() async {
    tz.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidInit);

    await _plugin.initialize(initSettings);

    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidImpl?.requestNotificationsPermission();
    await androidImpl?.requestExactAlarmsPermission();

    await scheduleDaily930PmReminder();
  }

  static Future<void> scheduleDaily930PmReminder() async {
    final now = tz.TZDateTime.now(tz.local);
    var scheduledTime = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      21,
      30,
    );

    if (scheduledTime.isBefore(now)) {
      scheduledTime = scheduledTime.add(const Duration(days: 1));
    }

    const androidDetails = AndroidNotificationDetails(
      'milk_order_cutoff_channel',
      '10 PM Order Lock Reminders',
      channelDescription: 'Daily 9:30 PM reminder to enter WhatsApp milk pauses and extras',
      importance: Importance.max,
      priority: Priority.high,
    );

    await _plugin.zonedSchedule(
      _dailyReminderId,
      '⏰ 30 Mins Left Before 10:00 PM Lock!',
      'Enter any WhatsApp vacation pauses or extra milk requests now so tomorrow’s Glass & Packet count locks accurately.',
      scheduledTime,
      const NotificationDetails(android: androidDetails),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }

  static Future<void> sendTestReminderNow() async {
    const androidDetails = AndroidNotificationDetails(
      'milk_order_cutoff_channel',
      '10 PM Order Lock Reminders',
      importance: Importance.max,
      priority: Priority.high,
    );

    await _plugin.show(
      931,
      '⏰ 9:30 PM Cutoff Reminder (Test)',
      'Check WhatsApp for tomorrow’s pauses or extra milk before the 10:00 PM auto-lock.',
      const NotificationDetails(android: androidDetails),
    );
  }
}
EOF


# ==============================================================================
# FILE 4/9: lib/core/services/backup_service.dart
# ==============================================================================
cat << 'EOF' > lib/core/services/backup_service.dart
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sqflite/sqflite.dart';
import '../database/app_database.dart';

class BackupService {
  static const String _dbFileName = 'milk_master_solo.db';

  static Future<void> exportBackupToShareSheet(BuildContext context) async {
    try {
      final db = await AppDatabase.instance.database;
      await db.rawQuery('PRAGMA wal_checkpoint(FULL);');
      await AppDatabase.instance.closeDatabase();

      final dbDir = await getDatabasesPath();
      final sourceFile = File(p.join(dbDir, _dbFileName));

      if (!await sourceFile.exists()) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No database found yet to back up.')),
          );
        }
        return;
      }

      final tempDir = await getTemporaryDirectory();
      final stamp = DateFormat('yyyy-MM-dd_HHmm').format(DateTime.now());
      final exportPath = p.join(tempDir.path, 'MilkMaster_Backup_$stamp.db');
      final exportedFile = await sourceFile.copy(exportPath);

      await AppDatabase.instance.database;

      await Share.shareXFiles(
        [XFile(exportedFile.path, mimeType: 'application/octet-stream')],
        subject: 'MilkMaster Farm & Delivery Backup ($stamp)',
        text: 'MilkMaster SQLite database backup ($stamp). Save to Google Drive or WhatsApp.',
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Backup failed: $e')),
        );
      }
    }
  }

  static Future<bool> restoreFromBackupFile(BuildContext context) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        allowMultiple: false,
      );

      if (result == null || result.files.single.path == null) {
        return false;
      }

      final pickedFile = File(result.files.single.path!);
      if (!await pickedFile.exists()) return false;

      final bytes = await pickedFile.openRead(0, 16).first;
      final header = String.fromCharCodes(bytes.take(15));
      if (header != 'SQLite format 3') {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Colors.red,
              content: Text('⚠️ Invalid file! Please select a valid MilkMaster .db backup file.'),
            ),
          );
        }
        return false;
      }

      await AppDatabase.instance.closeDatabase();

      final dbDir = await getDatabasesPath();
      final targetPath = p.join(dbDir, _dbFileName);
      final walFile = File('$targetPath-wal');
      final shmFile = File('$targetPath-shm');

      if (await walFile.exists()) await walFile.delete();
      if (await shmFile.exists()) await shmFile.delete();

      await pickedFile.copy(targetPath);
      await AppDatabase.instance.database;

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Colors.green,
            content: Text('✅ Database restored! All farm, customer, and billing records updated.'),
          ),
        );
      }
      return true;
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Restore failed: $e')),
        );
      }
      return false;
    }
  }

  static void showBackupRestoreSheet(
    BuildContext context, {
    VoidCallback? onRestored,
  }) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.backup, color: Colors.teal, size: 26),
                SizedBox(width: 10),
                Text(
                  'Backup & Restore Data',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Export your offline SQLite database (buffaloes, fodder stock, customers, route pins, and 1st–10th bills) to Google Drive or WhatsApp, or restore from an existing .db file.',
              style: TextStyle(color: Colors.grey.shade700, fontSize: 13.5),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.teal.shade700,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: () async {
                  Navigator.pop(ctx);
                  await exportBackupToShareSheet(context);
                },
                icon: const Icon(Icons.cloud_upload),
                label: const Text(
                  'Export Backup to Google Drive / WhatsApp',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: () async {
                  final confirm = await showDialog<bool>(
                    context: ctx,
                    builder: (dCtx) => AlertDialog(
                      title: const Text('Restore Database Backup?'),
                      content: const Text(
                        'This will replace your current phone records with the selected backup file. Continue?',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(dCtx, false),
                          child: const Text('Cancel'),
                        ),
                        ElevatedButton(
                          onPressed: () => Navigator.pop(dCtx, true),
                          child: const Text('Choose Backup File'),
                        ),
                      ],
                    ),
                  );

                  if (confirm == true && ctx.mounted) {
                    Navigator.pop(ctx);
                    final success = await restoreFromBackupFile(context);
                    if (success && onRestored != null) {
                      onRestored();
                    }
                  }
                },
                icon: const Icon(Icons.restore_page, color: Colors.teal),
                label: const Text('Restore from Backup File (.db)'),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
EOF


# ==============================================================================
# FILE 5/9: lib/modules/farm_supply/farm_screen.dart
# ==============================================================================
cat << 'EOF' > lib/modules/farm_supply/farm_screen.dart
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:nfc_manager/nfc_manager.dart';
import '../../core/database/app_database.dart';
import '../../core/services/dairy_engine.dart';

class FarmScreen extends StatefulWidget {
  const FarmScreen({super.key});

  @override
  State<FarmScreen> createState() => _FarmScreenState();
}

class _FarmScreenState extends State<FarmScreen> {
  final String _today = DateFormat('yyyy-MM-dd').format(DateTime.now());
  Map<String, double> _costStats = {
    'totalYield': 0,
    'netSaleable': 0,
    'totalExpense': 0,
    'costPerLiter': 0,
  };
  List<Map<String, dynamic>> _buffaloes = [];
  List<Map<String, dynamic>> _fodder = [];
  List<Map<String, dynamic>> _todayOtherExpenses = [];
  bool _scanningNfc = false;
  String _buffaloSearchQuery = '';

  static const List<String> _lactationStages = [
    'Early Milking',
    'Peak Milking',
    'Mid Milking',
    'Late Milking',
    'Dry / Pregnant',
    'Heifer / Calf',
  ];

  static const List<String> _expenseCategories = [
    'Labor',
    'Electricity',
    'Vet / Medicine',
    'Equipment / Shed',
    'Other',
  ];

  @override
  void initState() {
    super.initState();
    _refreshFarmData();
  }

  @override
  void dispose() {
    if (_scanningNfc) {
      NfcManager.instance.stopSession();
    }
    super.dispose();
  }

  Future<void> _refreshFarmData() async {
    final db = await AppDatabase.instance.database;
    final stats = await DairyEngine.getProductionCostStats(_today);
    final bufs = await db.query('buffaloes', orderBy: 'tag_number ASC');
    final fod = await db.query('fodder_inventory');
    final otherExp = await db.query(
      'daily_farm_expenses',
      where: 'expense_date = ? AND other_cost_inr > 0',
      whereArgs: [_today],
      orderBy: 'id DESC',
    );

    if (!mounted) return;
    setState(() {
      _costStats = stats;
      _buffaloes = bufs.map((e) => Map<String, dynamic>.from(e)).toList();
      _fodder = fod.map((e) => Map<String, dynamic>.from(e)).toList();
      _todayOtherExpenses =
          otherExp.map((e) => Map<String, dynamic>.from(e)).toList();
    });
  }

  String _extractNfcUid(NfcTag tag) {
    final data = tag.data;
    final techKeys = [
      'nfca',
      'nfcb',
      'nfcf',
      'nfcv',
      'isodep',
      'mifareultralight',
      'mifareclassic',
    ];
    for (final key in techKeys) {
      final rawId = data[key]?['identifier'];
      if (rawId is List) {
        return rawId
            .map((b) => (b as int).toRadixString(16).padLeft(2, '0'))
            .join(':')
            .toUpperCase();
      }
    }
    return '';
  }

  Future<void> _startNfcScan() async {
    final available = await NfcManager.instance.isAvailable();
    if (!available) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                'NFC is off or unavailable. Search by buffalo name or tap "+ Add Buffalo".'),
          ),
        );
      }
      return;
    }

    setState(() => _scanningNfc = true);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('📡 Hold phone near buffalo’s NFC ear/collar tag...'),
          duration: Duration(seconds: 3),
        ),
      );
    }

    NfcManager.instance.startSession(onDiscovered: (NfcTag tag) async {
      final uid = _extractNfcUid(tag);
      await NfcManager.instance.stopSession();
      if (!mounted) return;
      setState(() => _scanningNfc = false);

      if (uid.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Could not read tag UID. Please try again.')),
        );
        return;
      }

      final match = _buffaloes.where(
        (b) => (b['nfc_uid'] ?? '').toString().toUpperCase() == uid,
      );

      if (match.isNotEmpty) {
        _showLogYieldDialog(match.first);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Unlinked NFC Tag ($uid) detected!'),
            duration: const Duration(seconds: 6),
            action: SnackBarAction(
              label: 'Register / Link',
              onPressed: () => _showBuffaloFormDialog(preScannedNfcUid: uid),
            ),
          ),
        );
      }
    });
  }

  Future<void> _openBuffaloYieldHistorySheet(
      Map<String, dynamic> buffalo) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return FutureBuilder<List<Map<String, dynamic>>>(
              future: () async {
                final db = await AppDatabase.instance.database;
                final rows = await db.query(
                  'milk_yield_logs',
                  where: 'buffalo_id = ?',
                  whereArgs: [buffalo['id']],
                  orderBy: 'log_date DESC, id DESC',
                  limit: 40,
                );
                return rows.map((e) => Map<String, dynamic>.from(e)).toList();
              }(),
              builder: (context, snapshot) {
                if (!snapshot.hasData) {
                  return const SizedBox(
                    height: 300,
                    child: Center(child: CircularProgressIndicator()),
                  );
                }

                final logs = snapshot.data!;
                final Map<String, Map<String, double>> dailyMap = {};
                for (final row in logs) {
                  final date = row['log_date'].toString();
                  final shift = row['shift'].toString();
                  final liters = (row['liters'] as num).toDouble();

                  dailyMap.putIfAbsent(
                      date, () => {'MORNING': 0.0, 'EVENING': 0.0, 'TOTAL': 0.0});
                  if (shift == 'MORNING') {
                    dailyMap[date]!['MORNING'] =
                        dailyMap[date]!['MORNING']! + liters;
                  } else {
                    dailyMap[date]!['EVENING'] =
                        dailyMap[date]!['EVENING']! + liters;
                  }
                  dailyMap[date]!['TOTAL'] = dailyMap[date]!['TOTAL']! + liters;
                }

                final chartDates = dailyMap.keys.take(7).toList().reversed.toList();
                double maxDailyLiters = 1.0;
                double sum7Days = 0.0;
                for (final d in chartDates) {
                  final tot = dailyMap[d]!['TOTAL']!;
                  sum7Days += tot;
                  maxDailyLiters = math.max(maxDailyLiters, tot);
                }
                final avgDaily =
                    chartDates.isNotEmpty ? (sum7Days / chartDates.length) : 0.0;

                return DraggableScrollableSheet(
                  expand: false,
                  initialChildSize: 0.78,
                  maxChildSize: 0.94,
                  builder: (_, scrollController) {
                    return Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${buffalo['name']} (${buffalo['tag_number']})',
                                      style: const TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.bold),
                                    ),
                                    Text(
                                      '${buffalo['lactation_stage']} • 7-Day Avg: ${avgDaily.toStringAsFixed(1)} L/day',
                                      style: TextStyle(
                                          color: Colors.teal.shade800,
                                          fontWeight: FontWeight.w600),
                                    ),
                                  ],
                                ),
                              ),
                              ElevatedButton.icon(
                                onPressed: () async {
                                  Navigator.pop(ctx);
                                  _showLogYieldDialog(buffalo);
                                },
                                icon: const Icon(Icons.add, size: 18),
                                label: const Text('Log Milk'),
                              ),
                            ],
                          ),
                          const Divider(height: 20),
                          if (logs.isEmpty)
                            const Expanded(
                              child: Center(
                                child: Text(
                                  'No milk yield entries recorded for this buffalo yet.\nTap "Log Milk" above to record her first shift.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: Colors.grey),
                                ),
                              ),
                            )
                          else ...[
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: Colors.teal.shade50,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      const Text(
                                        'RECENT DAILY YIELD (LITERS)',
                                        style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.bold),
                                      ),
                                      Row(
                                        children: [
                                          Container(
                                              width: 10,
                                              height: 10,
                                              color: Colors.amber.shade700),
                                          const SizedBox(width: 4),
                                          const Text('AM',
                                              style: TextStyle(fontSize: 11)),
                                          const SizedBox(width: 8),
                                          Container(
                                              width: 10,
                                              height: 10,
                                              color: Colors.teal.shade700),
                                          const SizedBox(width: 4),
                                          const Text('PM',
                                              style: TextStyle(fontSize: 11)),
                                        ],
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 14),
                                  SizedBox(
                                    height: 135,
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceAround,
                                      children: chartDates.map((dateStr) {
                                        final am = dailyMap[dateStr]!['MORNING']!;
                                        final pm = dailyMap[dateStr]!['EVENING']!;
                                        final tot = dailyMap[dateStr]!['TOTAL']!;
                                        const maxBarHeight = 88.0;

                                        final amHeight =
                                            (am / maxDailyLiters) * maxBarHeight;
                                        final pmHeight =
                                            (pm / maxDailyLiters) * maxBarHeight;
                                        final shortDate = dateStr.length >= 5
                                            ? dateStr.substring(5)
                                            : dateStr;

                                        return Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.end,
                                          children: [
                                            Text(
                                              tot.toStringAsFixed(1),
                                              style: const TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold),
                                            ),
                                            const SizedBox(height: 4),
                                            ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                              child: Column(
                                                children: [
                                                  if (pm > 0)
                                                    Container(
                                                      width: 24,
                                                      height: pmHeight,
                                                      color:
                                                          Colors.teal.shade700,
                                                    ),
                                                  if (am > 0)
                                                    Container(
                                                      width: 24,
                                                      height: amHeight,
                                                      color:
                                                          Colors.amber.shade700,
                                                    ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(height: 5),
                                            Text(
                                              shortDate,
                                              style: TextStyle(
                                                  fontSize: 10.5,
                                                  color: Colors.grey.shade800),
                                            ),
                                          ],
                                        );
                                      }).toList(),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                            const Text(
                              'Shift-by-Shift Milk Log',
                              style: TextStyle(
                                  fontSize: 15, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            Expanded(
                              child: ListView.builder(
                                controller: scrollController,
                                itemCount: logs.length,
                                itemBuilder: (_, idx) {
                                  final log = logs[idx];
                                  final isMorning = log['shift'] == 'MORNING';
                                  final liters =
                                      (log['liters'] as num).toDouble();
                                  final ded =
                                      (log['home_calf_deduction'] as num)
                                          .toDouble();

                                  return Card(
                                    margin: const EdgeInsets.only(bottom: 8),
                                    child: ListTile(
                                      dense: true,
                                      leading: CircleAvatar(
                                        backgroundColor: isMorning
                                            ? Colors.amber.shade100
                                            : Colors.teal.shade100,
                                        child: Icon(
                                          isMorning
                                              ? Icons.wb_sunny_outlined
                                              : Icons.nights_stay_outlined,
                                          size: 18,
                                          color: isMorning
                                              ? Colors.orange.shade900
                                              : Colors.teal.shade900,
                                        ),
                                      ),
                                      title: Text(
                                        '${log['log_date']} • ${isMorning ? "Morning" : "Evening"}',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold),
                                      ),
                                      subtitle: Text(
                                        'Total: ${liters.toStringAsFixed(1)} L  •  Home/Calf: ${ded.toStringAsFixed(1)} L',
                                      ),
                                      trailing: IconButton(
                                        tooltip: 'Delete Entry',
                                        icon: const Icon(Icons.delete_outline,
                                            size: 20, color: Colors.redAccent),
                                        onPressed: () async {
                                          final db = await AppDatabase
                                              .instance.database;
                                          await db.delete(
                                            'milk_yield_logs',
                                            where: 'id = ?',
                                            whereArgs: [log['id']],
                                          );
                                          setSheetState(() {});
                                          _refreshFarmData();
                                        },
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  Future<void> _showAddDailyExpenseDialog() async {
    String selectedCategory = 'Labor';
    final amountCtrl = TextEditingController();
    final noteCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('+ Add Daily Farm Expense'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Select Expense Category:',
                    style:
                        TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _expenseCategories.map((cat) {
                    return ChoiceChip(
                      label: Text(cat),
                      selected: selectedCategory == cat,
                      onSelected: (_) =>
                          setDialogState(() => selectedCategory = cat),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amountCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Amount Paid Today (₹) *',
                    prefixText: '₹ ',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: noteCtrl,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Details / Note (e.g. Worker shift, Vet visit)',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                final amount = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
                if (amount <= 0) return;

                final noteDetail = noteCtrl.text.trim();
                final formattedNote = noteDetail.isEmpty
                    ? '[$selectedCategory]'
                    : '[$selectedCategory] $noteDetail';

                final db = await AppDatabase.instance.database;
                await db.insert('daily_farm_expenses', {
                  'expense_date': _today,
                  'fodder_id': null,
                  'qty_used_kg': 0.0,
                  'other_cost_inr': amount,
                  'notes': formattedNote,
                });

                if (ctx.mounted) Navigator.pop(ctx);
                _refreshFarmData();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                          'Added ₹${amount.toStringAsFixed(0)} ($selectedCategory) to today’s cost!'),
                    ),
                  );
                }
              },
              child: const Text('Save Expense'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showBuffaloFormDialog({
    Map<String, dynamic>? existingBuffalo,
    String? preScannedNfcUid,
  }) async {
    final isEditing = existingBuffalo != null;
    final suggestedTag =
        'BUF-${(_buffaloes.length + 1).toString().padLeft(2, '0')}';

    final tagCtrl = TextEditingController(
      text: isEditing ? existingBuffalo['tag_number'].toString() : suggestedTag,
    );
    final nameCtrl = TextEditingController(
      text: isEditing ? (existingBuffalo['name'] ?? '').toString() : '',
    );

    String? linkedNfcUid = isEditing
        ? existingBuffalo['nfc_uid']?.toString()
        : preScannedNfcUid;
    if (linkedNfcUid != null && linkedNfcUid.trim().isEmpty) {
      linkedNfcUid = null;
    }

    String stage = isEditing &&
            _lactationStages.contains(existingBuffalo['lactation_stage'])
        ? existingBuffalo['lactation_stage'].toString()
        : 'Peak Milking';

    DateTime nextHealthDate = DateTime.now().add(const Duration(days: 30));
    if (isEditing &&
        existingBuffalo['next_health_date'] != null &&
        existingBuffalo['next_health_date'].toString().isNotEmpty) {
      nextHealthDate =
          DateTime.tryParse(existingBuffalo['next_health_date'].toString()) ??
              nextHealthDate;
    }

    bool listeningForLinkTag = false;
    String? statusNote;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          Future<void> startLinkNfcSession() async {
            final available = await NfcManager.instance.isAvailable();
            if (!available) {
              setDialogState(() {
                statusNote =
                    'NFC is disabled in phone settings. You can still save by Name.';
              });
              return;
            }

            setDialogState(() {
              listeningForLinkTag = true;
              statusNote = 'Hold phone close to the ear/collar NFC tag now...';
            });

            NfcManager.instance.startSession(onDiscovered: (NfcTag tag) async {
              final scannedUid = _extractNfcUid(tag);
              await NfcManager.instance.stopSession();

              if (!ctx.mounted) return;
              if (scannedUid.isEmpty) {
                setDialogState(() {
                  listeningForLinkTag = false;
                  statusNote = 'Tag read failed. Tap Scan again.';
                });
                return;
              }

              final duplicate = _buffaloes.where((b) =>
                  (b['nfc_uid'] ?? '').toString().toUpperCase() == scannedUid &&
                  (!isEditing || b['id'] != existingBuffalo['id']));

              if (duplicate.isNotEmpty) {
                setDialogState(() {
                  listeningForLinkTag = false;
                  statusNote =
                      '⚠️ Tag $scannedUid is already linked to ${duplicate.first['name']} (${duplicate.first['tag_number']}).';
                });
                return;
              }

              setDialogState(() {
                linkedNfcUid = scannedUid;
                listeningForLinkTag = false;
                statusNote = '✅ Linked NFC Tag: $scannedUid';
              });
            });
          }

          return AlertDialog(
            title: Text(isEditing
                ? 'Edit ${existingBuffalo['name']}'
                : 'Register New Buffalo'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: nameCtrl,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Buffalo Name / Breed * (e.g. Kali - Murrah)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: tagCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Tag Number (Auto-filled if blank)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: stage,
                    decoration:
                        const InputDecoration(labelText: 'Lactation / Status'),
                    items: _lactationStages
                        .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                        .toList(),
                    onChanged: (v) => setDialogState(() => stage = v!),
                  ),
                  const SizedBox(height: 10),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Next Health / AI / Calving Date',
                        style: TextStyle(fontSize: 13.5)),
                    subtitle: Text(
                      DateFormat('dd MMM yyyy').format(nextHealthDate),
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, color: Colors.teal),
                    ),
                    trailing: OutlinedButton.icon(
                      icon: const Icon(Icons.calendar_today, size: 16),
                      label: const Text('Change'),
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: nextHealthDate,
                          firstDate:
                              DateTime.now().subtract(const Duration(days: 30)),
                          lastDate: DateTime.now().add(const Duration(days: 400)),
                        );
                        if (picked != null) {
                          setDialogState(() => nextHealthDate = picked);
                        }
                      },
                    ),
                  ),
                  const Divider(),
                  const Text(
                    'Optional NFC Ear / Collar Tag',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: linkedNfcUid != null
                          ? Colors.teal.shade50
                          : Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.contactless,
                              color: linkedNfcUid != null
                                  ? Colors.teal
                                  : Colors.grey,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                linkedNfcUid != null
                                    ? 'UID: $linkedNfcUid'
                                    : 'No NFC tag assigned (Name lookup active)',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600, fontSize: 13),
                              ),
                            ),
                            if (linkedNfcUid != null)
                              IconButton(
                                tooltip: 'Unlink NFC Tag',
                                icon: const Icon(Icons.close, size: 18),
                                onPressed: () => setDialogState(() {
                                  linkedNfcUid = null;
                                  statusNote = null;
                                }),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: listeningForLinkTag
                                ? null
                                : startLinkNfcSession,
                            icon: listeningForLinkTag
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2),
                                  )
                                : const Icon(Icons.nfc, size: 18),
                            label: Text(listeningForLinkTag
                                ? 'Waiting for NFC Tap...'
                                : (linkedNfcUid == null
                                    ? 'Scan & Link NFC Tag'
                                    : 'Re-Scan Different Tag')),
                          ),
                        ),
                        if (statusNote != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            statusNote!,
                            style: TextStyle(
                              fontSize: 12,
                              color: statusNote!.startsWith('⚠️')
                                  ? Colors.red.shade800
                                  : Colors.teal.shade900,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () async {
                  if (listeningForLinkTag) {
                    await NfcManager.instance.stopSession();
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () async {
                  final enteredName = nameCtrl.text.trim();
                  final cleanTag = tagCtrl.text.trim().isEmpty
                      ? suggestedTag
                      : tagCtrl.text.trim().toUpperCase();

                  if (enteredName.isEmpty && tagCtrl.text.trim().isEmpty) {
                    setDialogState(() {
                      statusNote =
                          '⚠️ Enter at least a Buffalo Name or Tag Number.';
                    });
                    return;
                  }

                  if (listeningForLinkTag) {
                    await NfcManager.instance.stopSession();
                  }

                  final db = await AppDatabase.instance.database;
                  final payload = {
                    'tag_number': cleanTag,
                    'nfc_uid': linkedNfcUid,
                    'name': enteredName.isEmpty ? cleanTag : enteredName,
                    'lactation_stage': stage,
                    'next_health_date':
                        DateFormat('yyyy-MM-dd').format(nextHealthDate),
                  };

                  try {
                    if (isEditing) {
                      await db.update(
                        'buffaloes',
                        payload,
                        where: 'id = ?',
                        whereArgs: [existingBuffalo['id']],
                      );
                    } else {
                      await db.insert('buffaloes', payload);
                    }
                    if (ctx.mounted) Navigator.pop(ctx);
                    _refreshFarmData();
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(isEditing
                              ? 'Updated ${payload['name']}!'
                              : 'Registered ${payload['name']}!'),
                        ),
                      );
                    }
                  } catch (_) {
                    setDialogState(() {
                      statusNote =
                          '⚠️ Tag "$cleanTag" already exists. Pick a different tag.';
                    });
                  }
                },
                child: Text(isEditing ? 'Save Changes' : 'Save Buffalo'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showLogYieldDialog(Map<String, dynamic> buffalo) {
    final litersCtrl = TextEditingController();
    final deductionCtrl = TextEditingController(text: '0.5');
    String shift = 'MORNING';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Log Milk: ${buffalo['name']} (${buffalo['tag_number']})'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: shift,
                items: const [
                  DropdownMenuItem(
                      value: 'MORNING', child: Text('Morning Shift')),
                  DropdownMenuItem(
                      value: 'EVENING', child: Text('Evening Shift')),
                ],
                onChanged: (v) => setDialogState(() => shift = v!),
              ),
              TextField(
                controller: litersCtrl,
                keyboardType: TextInputType.number,
                decoration:
                    const InputDecoration(labelText: 'Milk Yield (Liters)'),
              ),
              TextField(
                controller: deductionCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Home / Calf Deduction (Liters)'),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                final db = await AppDatabase.instance.database;
                await db.insert('milk_yield_logs', {
                  'buffalo_id': buffalo['id'],
                  'log_date': _today,
                  'shift': shift,
                  'liters': double.tryParse(litersCtrl.text) ?? 0.0,
                  'home_calf_deduction':
                      double.tryParse(deductionCtrl.text) ?? 0.0,
                });
                if (ctx.mounted) Navigator.pop(ctx);
                _refreshFarmData();
              },
              child: const Text('Save Yield'),
            ),
          ],
        ),
      ),
    );
  }

  void _showRestockFodderDialog({Map<String, dynamic>? preselectedItem}) {
    int? selectedId = preselectedItem != null
        ? preselectedItem['id'] as int
        : (_fodder.isNotEmpty ? _fodder.first['id'] as int : -1);

    final newNameCtrl = TextEditingController();
    final purchasedKgCtrl = TextEditingController();
    final totalBillCtrl = TextEditingController();
    final alertLimitCtrl = TextEditingController(text: '100');

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final qty = double.tryParse(purchasedKgCtrl.text) ?? 0.0;
          final totalPaid = double.tryParse(totalBillCtrl.text) ?? 0.0;
          final calculatedRate = qty > 0 ? (totalPaid / qty) : 0.0;

          return AlertDialog(
            title: const Text('Restock Fodder / Dry Grass'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<int>(
                    value: selectedId,
                    decoration:
                        const InputDecoration(labelText: 'Select Fodder Item'),
                    items: [
                      ..._fodder.map((f) => DropdownMenuItem<int>(
                            value: f['id'] as int,
                            child: Text(
                                '${f['item_name']} (${f['stock_kg']} kg)'),
                          )),
                      const DropdownMenuItem<int>(
                        value: -1,
                        child: Text('+ Add New Fodder Type'),
                      ),
                    ],
                    onChanged: (val) => setDialogState(() => selectedId = val),
                  ),
                  if (selectedId == -1) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: newNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'New Fodder Name (e.g. Jowar Kadbi)',
                      ),
                    ),
                    TextField(
                      controller: alertLimitCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Low Stock Warning Level (kg)',
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  TextField(
                    controller: purchasedKgCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setDialogState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Quantity Purchased (kg) *',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: totalBillCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setDialogState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Total Purchase Bill Paid (₹) *',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Purchase Rate: ₹${calculatedRate.toStringAsFixed(2)} / kg',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.teal.shade800,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel')),
              ElevatedButton(
                onPressed: () async {
                  final addKg = double.tryParse(purchasedKgCtrl.text) ?? 0.0;
                  final paidInr = double.tryParse(totalBillCtrl.text) ?? 0.0;
                  if (addKg <= 0 || paidInr <= 0) return;

                  final db = await AppDatabase.instance.database;

                  if (selectedId == -1) {
                    if (newNameCtrl.text.trim().isEmpty) return;
                    await db.insert('fodder_inventory', {
                      'item_name': newNameCtrl.text.trim(),
                      'stock_kg': addKg,
                      'cost_per_kg': paidInr / addKg,
                      'low_stock_limit_kg':
                          double.tryParse(alertLimitCtrl.text) ?? 80.0,
                    });
                  } else {
                    final existing =
                        _fodder.firstWhere((f) => f['id'] == selectedId);
                    final oldStock = (existing['stock_kg'] as num).toDouble();
                    final oldCostPerKg =
                        (existing['cost_per_kg'] as num).toDouble();

                    final newTotalStock = oldStock + addKg;
                    final blendedCostPerKg =
                        ((oldStock * oldCostPerKg) + paidInr) / newTotalStock;

                    await db.update(
                      'fodder_inventory',
                      {
                        'stock_kg': newTotalStock,
                        'cost_per_kg': blendedCostPerKg,
                      },
                      where: 'id = ?',
                      whereArgs: [selectedId],
                    );
                  }

                  if (ctx.mounted) Navigator.pop(ctx);
                  _refreshFarmData();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                          content: Text(
                              'Added +${addKg.toStringAsFixed(0)} kg to fodder stock!')),
                    );
                  }
                },
                child: const Text('Add to Stock'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showLogFodderUsageDialog(Map<String, dynamic> fodderItem) {
    final kgCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Feed ${fodderItem['item_name']}'),
        content: TextField(
          controller: kgCtrl,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText:
                'Quantity Fed Today (kg) • Stock: ${fodderItem['stock_kg']} kg',
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final used = double.tryParse(kgCtrl.text) ?? 0.0;
              final db = await AppDatabase.instance.database;
              await db.insert('daily_farm_expenses', {
                'expense_date': _today,
                'fodder_id': fodderItem['id'],
                'qty_used_kg': used,
              });
              await db.rawUpdate(
                'UPDATE fodder_inventory SET stock_kg = MAX(0, stock_kg - ?) WHERE id = ?',
                [used, fodderItem['id']],
              );
              if (ctx.mounted) Navigator.pop(ctx);
              _refreshFarmData();
            },
            child: const Text('Deduct Stock'),
          ),
        ],
      ),
    );
  }

  bool _isHealthDateSoon(String? dateStr) {
    if (dateStr == null || dateStr.isEmpty) return false;
    final dt = DateTime.tryParse(dateStr);
    if (dt == null) return false;
    final daysAway = dt.difference(DateTime.now()).inDays;
    return daysAway <= 7;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Farm & Buffalo Analytics'),
        actions: [
          IconButton(
            tooltip: 'Scan Buffalo NFC Tag',
            icon: Icon(_scanningNfc ? Icons.nfc : Icons.contactless,
                color: Colors.teal),
            onPressed: _startNfcScan,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            color: Colors.teal.shade800,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('TODAY PRODUCTION COST PER LITER',
                          style:
                              TextStyle(color: Colors.white70, fontSize: 12)),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.amber.shade600,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                        ),
                        onPressed: _showAddDailyExpenseDialog,
                        icon: const Icon(Icons.receipt, size: 16),
                        label: const Text('+ Daily Expense',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '₹${_costStats['costPerLiter']!.toStringAsFixed(2)} / Liter',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 28,
                        fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Yield: ${_costStats['totalYield']!.toStringAsFixed(1)} L  |  '
                    'Saleable: ${_costStats['netSaleable']!.toStringAsFixed(1)} L  |  '
                    'Total Cost: ₹${_costStats['totalExpense']!.toStringAsFixed(0)}',
                    style: const TextStyle(color: Colors.white),
                  ),
                ],
              ),
            ),
          ),

          if (_todayOtherExpenses.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.amber.shade50,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.amber.shade300),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Today’s Operational Bills (Labor / Electricity / Vet)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                  ),
                  const SizedBox(height: 6),
                  ..._todayOtherExpenses.map((exp) => Row(
                        children: [
                          Expanded(
                            child: Text(
                              '• ${exp['notes'] ?? "Expense"}',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                          Text(
                            '₹${(exp['other_cost_inr'] as num).toStringAsFixed(0)}',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          IconButton(
                            constraints: const BoxConstraints(),
                            padding: const EdgeInsets.only(left: 8),
                            icon: const Icon(Icons.close,
                                size: 16, color: Colors.redAccent),
                            onPressed: () async {
                              final db = await AppDatabase.instance.database;
                              await db.delete(
                                'daily_farm_expenses',
                                where: 'id = ?',
                                whereArgs: [exp['id']],
                              );
                              _refreshFarmData();
                            },
                          ),
                        ],
                      )),
                ],
              ),
            ),
          ],

          const SizedBox(height: 16),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Buffaloes (${_buffaloes.length}) • Tap for History',
                  style: const TextStyle(
                      fontSize: 15.5, fontWeight: FontWeight.bold)),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.teal.shade700,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => _showBuffaloFormDialog(),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add Buffalo'),
              ),
            ],
          ),
          const SizedBox(height: 10),

          Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: InputDecoration(
                    hintText: 'Search buffalo name or tag...',
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onChanged: (val) =>
                      setState(() => _buffaloSearchQuery = val),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.indigo.shade700,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                ),
                onPressed: _startNfcScan,
                icon:
                    Icon(_scanningNfc ? Icons.nfc : Icons.contactless, size: 20),
                label: Text(_scanningNfc ? 'Scanning...' : 'Scan NFC'),
              ),
            ],
          ),
          const SizedBox(height: 10),

          ..._buffaloes.where((b) {
            final q = _buffaloSearchQuery.trim().toLowerCase();
            if (q.isEmpty) return true;
            final name = (b['name'] ?? '').toString().toLowerCase();
            final tag = (b['tag_number'] ?? '').toString().toLowerCase();
            final nfc = (b['nfc_uid'] ?? '').toString().toLowerCase();
            return name.contains(q) || tag.contains(q) || nfc.contains(q);
          }).map((b) {
            final hasNfc = (b['nfc_uid'] ?? '').toString().trim().isNotEmpty;
            final healthSoon = _isHealthDateSoon(b['next_health_date']?.toString());

            return Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _openBuffaloYieldHistorySheet(b),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: hasNfc
                            ? Colors.teal.shade100
                            : Colors.amber.shade100,
                        child: Icon(
                          hasNfc ? Icons.contactless : Icons.pets,
                          color: hasNfc
                              ? Colors.teal.shade800
                              : Colors.brown.shade700,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    '${b['name']} (${b['tag_number']})',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: hasNfc
                                        ? Colors.teal.shade50
                                        : Colors.grey.shade200,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: hasNfc
                                          ? Colors.teal.shade300
                                          : Colors.grey.shade400,
                                    ),
                                  ),
                                  child: Text(
                                    hasNfc ? 'NFC' : 'NAME ONLY',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: hasNfc
                                          ? Colors.teal.shade800
                                          : Colors.grey.shade700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${b['lactation_stage']} • Tap card for chart',
                              style: TextStyle(
                                  color: Colors.grey.shade700, fontSize: 12.5),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Health/Calving: ${b['next_health_date']}',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: healthSoon
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                                color: healthSoon
                                    ? Colors.deepOrange.shade700
                                    : Colors.grey.shade700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Edit Name / Health Date / NFC Tag',
                        icon:
                            const Icon(Icons.edit_outlined, color: Colors.teal),
                        onPressed: () =>
                            _showBuffaloFormDialog(existingBuffalo: b),
                      ),
                      ElevatedButton(
                        onPressed: () => _showLogYieldDialog(b),
                        child: const Text('+ Milk'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),

          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Fodder & Dry Grass Stock',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.teal.shade700,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => _showRestockFodderDialog(),
                icon: const Icon(Icons.add_shopping_cart, size: 18),
                label: const Text('Restock Fodder'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ..._fodder.map((f) {
            final stock = (f['stock_kg'] as num).toDouble();
            final isLow = stock <= (f['low_stock_limit_kg'] as num).toDouble();
            final rate = (f['cost_per_kg'] as num).toDouble();
            return Card(
              color: isLow ? Colors.red.shade50 : null,
              child: ListTile(
                title: Row(
                  children: [
                    Expanded(
                      child: Text('${f['item_name']}',
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    if (isLow)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.red.shade700,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text('LOW STOCK',
                            style:
                                TextStyle(color: Colors.white, fontSize: 10)),
                      ),
                  ],
                ),
                subtitle: Text(
                    'Remaining: ${stock.toStringAsFixed(1)} kg  •  Avg Rate: ₹${rate.toStringAsFixed(2)}/kg'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Buy More ${f['item_name']}',
                      icon: const Icon(Icons.add_box_outlined,
                          color: Colors.teal),
                      onPressed: () =>
                          _showRestockFodderDialog(preselectedItem: f),
                    ),
                    OutlinedButton(
                      onPressed: () => _showLogFodderUsageDialog(f),
                      child: const Text('Feed'),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}
EOF


# ==============================================================================
# FILE 6/9: lib/modules/delivery_route/delivery_route_screen.dart
# ==============================================================================
cat << 'EOF' > lib/modules/delivery_route/delivery_route_screen.dart
import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/database/app_database.dart';
import '../../core/services/dairy_engine.dart';

class DeliveryRouteScreen extends StatefulWidget {
  const DeliveryRouteScreen({super.key});

  @override
  State<DeliveryRouteScreen> createState() => _DeliveryRouteScreenState();
}

class _DeliveryRouteScreenState extends State<DeliveryRouteScreen> {
  GoogleMapController? _mapController;
  StreamSubscription<Position>? _positionSub;
  Position? _currentPosition;

  List<Map<String, dynamic>> _stops = [];
  Set<Marker> _markers = {};
  Set<Polyline> _polylines = {};

  final Set<String> _autoPoppedApartments = {};
  bool _isBottomSheetOpen = false;
  bool _sortTopToBottom = true;
  bool _loading = true;
  double _spareBufferLeft = 3.0;

  @override
  void initState() {
    super.initState();
    _initRouteAndGeofence();
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _mapController?.dispose();
    super.dispose();
  }

  Future<void> _initRouteAndGeofence() async {
    await _ensureLocationPermission();
    try {
      _currentPosition = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      );
    } catch (_) {}

    await _loadTodayRoute(autoSortByProximity: true);
    _startLiveGpsAndGeofenceStream();
  }

  Future<bool> _ensureLocationPermission() async {
    LocationPermission perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    return perm == LocationPermission.always || perm == LocationPermission.whileInUse;
  }

  void _startLiveGpsAndGeofenceStream() {
    _positionSub?.cancel();
    _positionSub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 5,
      ),
    ).listen((Position pos) {
      if (!mounted) return;
      _currentPosition = pos;
      _rebuildMapOverlays();
      _check40MeterGeofenceArrival(pos);
    });
  }

  void _check40MeterGeofenceArrival(Position pos) {
    final grouped = _groupStopsByApartment();

    for (final entry in grouped.entries) {
      final aptName = entry.key;
      final doors = entry.value;
      final hasPendingDoors = doors.any((d) => d['status'] == 'PENDING');
      if (!hasPendingDoors) continue;

      final aptLat = (doors.first['lat'] as num).toDouble();
      final aptLng = (doors.first['lng'] as num).toDouble();
      final distanceMeters = Geolocator.distanceBetween(
        pos.latitude,
        pos.longitude,
        aptLat,
        aptLng,
      );

      if (distanceMeters > 90.0) {
        _autoPoppedApartments.remove(aptName);
        continue;
      }

      if (distanceMeters <= 40.0 &&
          !_autoPoppedApartments.contains(aptName) &&
          !_isBottomSheetOpen) {
        _autoPoppedApartments.add(aptName);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.teal.shade800,
            content: Text('📍 Arrived at $aptName (${distanceMeters.toStringAsFixed(0)}m) — Opening doors'),
            duration: const Duration(seconds: 2),
          ),
        );
        _openApartmentBottomSheet(aptName);
        break;
      }
    }
  }

  Future<void> _loadTodayRoute({bool autoSortByProximity = false}) async {
    if (_stops.isEmpty) setState(() => _loading = true);

    await DairyEngine.generateTomorrowManifest(bufferLiters: 3.0);
    final db = await AppDatabase.instance.database;

    final orderDir = _sortTopToBottom ? 'DESC' : 'ASC';
    final rows = await db.rawQuery('''
      SELECT m.*, c.name, c.phone, c.apartment_name, c.block_name, c.floor_no,
             c.door_no, c.lat, c.lng, c.plan_type, c.rate_per_liter, c.pending_glass_bottles
      FROM delivery_manifest m
      JOIN customers c ON m.customer_id = c.id
      WHERE m.status != 'PAUSED'
      ORDER BY c.apartment_name ASC, c.floor_no $orderDir, c.door_no ASC
    ''');

    final loaded = rows.map((e) => Map<String, dynamic>.from(e)).toList();

    if (autoSortByProximity && _currentPosition != null) {
      _sortStopsNearestNeighbor(loaded, _currentPosition!);
    }

    if (!mounted) return;
    setState(() {
      _stops = loaded;
      _loading = false;
    });
    await _rebuildMapOverlays();
  }

  void _sortStopsNearestNeighbor(List<Map<String, dynamic>> list, Position startPos) {
    if (list.isEmpty) return;

    final Map<String, List<Map<String, dynamic>>> byApt = {};
    for (final item in list) {
      byApt.putIfAbsent(item['apartment_name'].toString(), () => []).add(item);
    }

    final remainingApts = byApt.keys.toList();
    final List<Map<String, dynamic>> ordered = [];
    double curLat = startPos.latitude;
    double curLng = startPos.longitude;

    while (remainingApts.isNotEmpty) {
      remainingApts.sort((a, b) {
        final dA = Geolocator.distanceBetween(
            curLat, curLng, (byApt[a]!.first['lat'] as num).toDouble(), (byApt[a]!.first['lng'] as num).toDouble());
        final dB = Geolocator.distanceBetween(
            curLat, curLng, (byApt[b]!.first['lat'] as num).toDouble(), (byApt[b]!.first['lng'] as num).toDouble());
        return dA.compareTo(dB);
      });

      final nearestApt = remainingApts.removeAt(0);
      final aptDoors = byApt[nearestApt]!;
      ordered.addAll(aptDoors);
      curLat = (aptDoors.first['lat'] as num).toDouble();
      curLng = (aptDoors.first['lng'] as num).toDouble();
    }

    list
      ..clear()
      ..addAll(ordered);
  }

  Map<String, List<Map<String, dynamic>>> _groupStopsByApartment() {
    final Map<String, List<Map<String, dynamic>>> grouped = {};
    for (final s in _stops) {
      grouped.putIfAbsent(s['apartment_name'].toString(), () => []).add(s);
    }
    return grouped;
  }

  Future<BitmapDescriptor> _createNumberedPinIcon(int number, bool isCompleted) async {
    const double size = 96;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const center = Offset(size / 2, size / 2);

    final borderPaint = Paint()..color = Colors.white;
    canvas.drawCircle(center, size / 2.2, borderPaint);

    final fillPaint = Paint()
      ..color = isCompleted ? Colors.green.shade700 : Colors.teal.shade700;
    canvas.drawCircle(center, size / 2.6, fillPaint);

    final textPainter = TextPainter(
      text: TextSpan(
        text: '$number',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 38,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    textPainter.paint(
      canvas,
      Offset(center.dx - textPainter.width / 2, center.dy - textPainter.height / 2),
    );

    final img = await recorder.endRecording().toImage(size.toInt(), size.toInt());
    final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
    return BitmapDescriptor.bytes(byteData!.buffer.asUint8List());
  }

  Future<void> _rebuildMapOverlays() async {
    final grouped = _groupStopsByApartment();
    final aptNames = grouped.keys.toList();

    final Set<Marker> newMarkers = {};
    final List<LatLng> routePoints = [];

    if (_currentPosition != null) {
      routePoints.add(LatLng(_currentPosition!.latitude, _currentPosition!.longitude));
    }

    for (int i = 0; i < aptNames.length; i++) {
      final aptName = aptNames[i];
      final doors = grouped[aptName]!;
      final lat = (doors.first['lat'] as num).toDouble();
      final lng = (doors.first['lng'] as num).toDouble();
      final point = LatLng(lat, lng);

      final isCompleted = doors.every((d) => d['status'] != 'PENDING');
      final totalLiters = doors.fold<double>(
          0, (sum, d) => sum + (d['scheduled_qty'] as num) + (d['extra_qty'] as num));

      if (!isCompleted) {
        routePoints.add(point);
      }

      final icon = await _createNumberedPinIcon(i + 1, isCompleted);
      newMarkers.add(
        Marker(
          markerId: MarkerId(aptName),
          position: point,
          icon: icon,
          infoWindow: InfoWindow(
            title: '#${i + 1} $aptName',
            snippet: '${doors.length} Doors • ${totalLiters.toStringAsFixed(1)} L (Tap to open)',
            onTap: () => _openApartmentBottomSheet(aptName),
          ),
          onTap: () => _openApartmentBottomSheet(aptName),
        ),
      );
    }

    final Set<Polyline> newPolylines = {};
    if (routePoints.length >= 2) {
      newPolylines.add(
        Polyline(
          polylineId: const PolylineId('active_delivery_route'),
          points: routePoints,
          color: Colors.teal.shade700,
          width: 5,
        ),
      );
    }

    if (mounted) {
      setState(() {
        _markers = newMarkers;
        _polylines = newPolylines;
      });
    }
  }

  Future<void> _launchTurnByTurnNavigation(double lat, double lng) async {
    final navUri = Uri.parse('google.navigation:q=$lat,$lng&mode=d');
    final webFallback = Uri.parse(
        'https://www.google.com/maps/dir/?api=1&destination=$lat,$lng&travelmode=driving');

    if (await canLaunchUrl(navUri)) {
      await launchUrl(navUri, mode: LaunchMode.externalApplication);
    } else {
      await launchUrl(webFallback, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _launchFullMultiStopRoute() async {
    final grouped = _groupStopsByApartment();
    final pendingApts = grouped.values
        .where((doors) => doors.any((d) => d['status'] == 'PENDING'))
        .toList();

    if (pendingApts.isEmpty) return;

    final dest = pendingApts.last.first;
    final destStr = '${dest['lat']},${dest['lng']}';

    final waypoints = pendingApts
        .take(pendingApts.length - 1)
        .map((doors) => '${doors.first['lat']},${doors.first['lng']}')
        .join('|');

    final url = waypoints.isEmpty
        ? 'https://www.google.com/maps/dir/?api=1&destination=$destStr&travelmode=driving'
        : 'https://www.google.com/maps/dir/?api=1&destination=$destStr&waypoints=$waypoints&travelmode=driving';

    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _markDelivered(Map<String, dynamic> item, bool delivered) async {
    final db = await AppDatabase.instance.database;
    final totalQty =
        (item['scheduled_qty'] as num).toDouble() + (item['extra_qty'] as num).toDouble();
    final rate = (item['rate_per_liter'] as num).toDouble();
    final amount = delivered ? (totalQty * rate) : 0.0;
    final newStatus = delivered ? 'DELIVERED' : 'PENDING';

    await db.update(
      'delivery_manifest',
      {'status': newStatus, 'billed_amount': amount},
      where: 'id = ?',
      whereArgs: [item['id']],
    );

    final bottleDelta = (delivered && item['plan_type'] == 'GLASS') ? totalQty.ceil() : 0;
    await db.rawUpdate('''
      UPDATE customers
      SET running_balance = running_balance + ?,
          pending_glass_bottles = pending_glass_bottles + ?
      WHERE id = ?
    ''', [
      delivered ? amount : -(item['billed_amount'] as num).toDouble(),
      bottleDelta,
      item['customer_id']
    ]);

    await _loadTodayRoute();
  }

  Future<void> _addSpotExtra(Map<String, dynamic> item, double addLiters) async {
    if (_spareBufferLeft < addLiters) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Not enough spare buffer milk left in crate!')),
      );
      return;
    }
    final db = await AppDatabase.instance.database;
    final newExtra = (item['extra_qty'] as num).toDouble() + addLiters;

    await db.update(
      'delivery_manifest',
      {'extra_qty': newExtra},
      where: 'id = ?',
      whereArgs: [item['id']],
    );

    setState(() => _spareBufferLeft -= addLiters);
    await _loadTodayRoute();
  }

  Future<void> _recordEmptyBottleReturn(Map<String, dynamic> item, int count) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      'delivery_manifest',
      {'bottles_returned': (item['bottles_returned'] as int) + count},
      where: 'id = ?',
      whereArgs: [item['id']],
    );
    await db.rawUpdate('''
      UPDATE customers
      SET pending_glass_bottles = MAX(0, pending_glass_bottles - ?)
      WHERE id = ?
    ''', [count, item['customer_id']]);

    await _loadTodayRoute();
  }

  Future<void> _markDoorLocked(Map<String, dynamic> item) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      'delivery_manifest',
      {'status': 'LOCKED', 'billed_amount': 0.0},
      where: 'id = ?',
      whereArgs: [item['id']],
    );
    await _loadTodayRoute();
  }

  Future<void> _showDoorstepLeaveDialog(Map<String, dynamic> customer) async {
    int pauseDays = 4;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final start = DateTime.now().add(const Duration(days: 1));
          final end = DateTime.now().add(Duration(days: pauseDays));
          final resumeDate = end.add(const Duration(days: 1));

          return AlertDialog(
            title: Text('⏸ Pause: ${customer['name']}'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Customer leaving town starting tomorrow for:'),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [1, 2, 3, 4, 5, 7].map((days) {
                    return ChoiceChip(
                      label: Text('$days ${days == 1 ? "Day" : "Days"}'),
                      selected: pauseDays == days,
                      onSelected: (_) => setDialogState(() => pauseDays = days),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                Text(
                  '• Paused: ${DateFormat('dd MMM').format(start)} – ${DateFormat('dd MMM').format(end)}\n'
                  '• Auto-Resumes on: ${DateFormat('dd MMM yyyy').format(resumeDate)}',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: Colors.teal.shade800,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () async {
                  final db = await AppDatabase.instance.database;
                  await db.insert('order_overrides', {
                    'customer_id': customer['customer_id'],
                    'start_date': DateFormat('yyyy-MM-dd').format(start),
                    'end_date': DateFormat('yyyy-MM-dd').format(end),
                    'override_type': 'PAUSE',
                    'extra_qty': 0.0,
                  });
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Saved! ${customer['name']} paused for $pauseDays days. Will auto-resume on ${DateFormat('dd MMM').format(resumeDate)}.',
                        ),
                      ),
                    );
                  }
                },
                child: const Text('Save Doorstep Update'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _openApartmentBottomSheet(String apartmentName) {
    _isBottomSheetOpen = true;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final doors = _stops
                .where((s) => s['apartment_name'] == apartmentName)
                .toList();

            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.72,
              maxChildSize: 0.92,
              builder: (_, scrollController) {
                return Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              apartmentName,
                              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () async {
                              setState(() => _sortTopToBottom = !_sortTopToBottom);
                              await _loadTodayRoute();
                              setSheetState(() {});
                            },
                            icon: const Icon(Icons.swap_vert),
                            label: Text(_sortTopToBottom ? 'Top -> Bottom' : 'Bottom -> Top'),
                          ),
                        ],
                      ),
                      Text(
                        'Spare Buffer Left: ${_spareBufferLeft.toStringAsFixed(1)} L',
                        style: TextStyle(color: Colors.teal.shade700, fontWeight: FontWeight.w600),
                      ),
                      const Divider(),
                      Expanded(
                        child: ListView.builder(
                          controller: scrollController,
                          itemCount: doors.length,
                          itemBuilder: (_, idx) {
                            final d = doors[idx];
                            final isDelivered = d['status'] == 'DELIVERED';
                            final isLocked = d['status'] == 'LOCKED';
                            final isGlass = d['plan_type'] == 'GLASS';
                            final totalL = (d['scheduled_qty'] as num) + (d['extra_qty'] as num);

                            return Card(
                              color: isDelivered
                                  ? Colors.green.shade50
                                  : (isLocked ? Colors.orange.shade50 : Colors.white),
                              margin: const EdgeInsets.only(bottom: 10),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Checkbox(
                                          value: isDelivered,
                                          activeColor: Colors.green,
                                          onChanged: (val) async {
                                            await _markDelivered(d, val ?? false);
                                            setSheetState(() {});
                                          },
                                        ),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                'Floor ${d['floor_no']} • Door ${d['door_no']} (${d['name']})',
                                                style: const TextStyle(
                                                    fontWeight: FontWeight.bold, fontSize: 15),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                '${isGlass ? "🥛 Glass Bottle" : "📦 Packet"} • ${totalL.toStringAsFixed(1)} L'
                                                '${(d['extra_qty'] as num) > 0 ? " (+${d['extra_qty']}L Extra)" : ""}',
                                                style: TextStyle(
                                                  color: isGlass ? Colors.indigo : Colors.brown,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Send WhatsApp Delivery Update',
                                          icon: const Icon(Icons.chat, color: Colors.green),
                                          onPressed: () {
                                            final msg =
                                                'Namaste ${d['name']}, your ${totalL.toStringAsFixed(1)}L ${isGlass ? "Glass Bottle" : "Packet"} milk has been delivered at Door ${d['door_no']}.';
                                            DairyEngine.sendWhatsAppMessage(
                                                phone: d['phone'].toString(), message: msg);
                                          },
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: [
                                        ActionChip(
                                          avatar: const Icon(Icons.add_circle_outline, size: 16),
                                          label: const Text('+500ml Extra'),
                                          onPressed: () async {
                                            await _addSpotExtra(d, 0.5);
                                            setSheetState(() {});
                                          },
                                        ),
                                        ActionChip(
                                          avatar: const Icon(Icons.add_circle, size: 16),
                                          label: const Text('+1L Extra'),
                                          onPressed: () async {
                                            await _addSpotExtra(d, 1.0);
                                            setSheetState(() {});
                                          },
                                        ),
                                        if (isGlass)
                                          ActionChip(
                                            avatar: const Icon(Icons.recycling,
                                                size: 16, color: Colors.blue),
                                            label:
                                                Text('Empty +1 (Held: ${d['pending_glass_bottles']})'),
                                            onPressed: () async {
                                              await _recordEmptyBottleReturn(d, 1);
                                              setSheetState(() {});
                                            },
                                          ),
                                        ActionChip(
                                          avatar: const Icon(Icons.lock_clock,
                                              size: 16, color: Colors.deepOrange),
                                          label: Text(isLocked ? 'Locked (Unbilled)' : 'Door Locked'),
                                          onPressed: () async {
                                            await _markDoorLocked(d);
                                            setSheetState(() {});
                                          },
                                        ),
                                        ActionChip(
                                          avatar: const Icon(Icons.flight_takeoff,
                                              size: 16, color: Colors.purple),
                                          label: const Text('Leaving Town'),
                                          onPressed: () => _showDoorstepLeaveDialog(d),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    ).whenComplete(() {
      _isBottomSheetOpen = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final groupedPins = _groupStopsByApartment();
    final pinNames = groupedPins.keys.toList();

    double totalGlass = 0, totalPacket = 0;
    for (final s in _stops) {
      final q = (s['scheduled_qty'] as num).toDouble() + (s['extra_qty'] as num).toDouble();
      if (s['plan_type'] == 'GLASS') {
        totalGlass += q;
      } else {
        totalPacket += q;
      }
    }

    String? nextAptName;
    List<Map<String, dynamic>>? nextAptDoors;
    for (final apt in pinNames) {
      if (groupedPins[apt]!.any((d) => d['status'] == 'PENDING')) {
        nextAptName = apt;
        nextAptDoors = groupedPins[apt]!;
        break;
      }
    }

    final initialLatLng = _currentPosition != null
        ? LatLng(_currentPosition!.latitude, _currentPosition!.longitude)
        : (_stops.isNotEmpty
            ? LatLng((_stops.first['lat'] as num).toDouble(),
                (_stops.first['lng'] as num).toDouble())
            : const LatLng(17.3850, 78.4867));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Live Delivery Route'),
        actions: [
          IconButton(
            tooltip: 'Re-Optimize Shortest Route',
            icon: const Icon(Icons.alt_route),
            onPressed: () async {
              if (_currentPosition != null) {
                setState(() => _sortStopsNearestNeighbor(_stops, _currentPosition!));
                await _rebuildMapOverlays();
              }
            },
          ),
          IconButton(
            tooltip: 'Open Full Multi-Stop Route in Google Maps',
            icon: const Icon(Icons.directions),
            onPressed: _launchFullMultiStopRoute,
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
            color: Colors.teal.shade50,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                Text('🥛 Glass: ${totalGlass.toStringAsFixed(1)} L',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                Text('📦 Packets: ${totalPacket.toStringAsFixed(1)} L',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                Text('🛡 Buffer: ${_spareBufferLeft.toStringAsFixed(1)} L',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              ],
            ),
          ),
          Expanded(
            flex: 5,
            child: GoogleMap(
              initialCameraPosition: CameraPosition(target: initialLatLng, zoom: 14.5),
              myLocationEnabled: true,
              myLocationButtonEnabled: true,
              markers: _markers,
              polylines: _polylines,
              onMapCreated: (controller) => _mapController = controller,
            ),
          ),
          if (nextAptName != null && nextAptDoors != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              color: Colors.teal.shade900,
              child: Row(
                children: [
                  const Icon(Icons.navigation, color: Colors.amber),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('NEXT STOP (Auto-pops within 40m)',
                            style: TextStyle(color: Colors.white70, fontSize: 11)),
                        Text(
                          nextAptName,
                          style: const TextStyle(
                              color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.amber.shade600,
                      foregroundColor: Colors.black,
                    ),
                    onPressed: () => _launchTurnByTurnNavigation(
                      (nextAptDoors!.first['lat'] as num).toDouble(),
                      (nextAptDoors.first['lng'] as num).toDouble(),
                    ),
                    icon: const Icon(Icons.turn_right, size: 18),
                    label: const Text('Navigate'),
                  ),
                ],
              ),
            ),
          Expanded(
            flex: 5,
            child: ListView.builder(
              padding: const EdgeInsets.all(10),
              itemCount: pinNames.length,
              itemBuilder: (_, idx) {
                final aptName = pinNames[idx];
                final doors = groupedPins[aptName]!;
                final completedCount = doors.where((d) => d['status'] != 'PENDING').length;
                final aptLiters = doors.fold<double>(
                    0, (sum, d) => sum + (d['scheduled_qty'] as num) + (d['extra_qty'] as num));

                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    onTap: () {
                      _mapController?.animateCamera(
                        CameraUpdate.newLatLngZoom(
                          LatLng((doors.first['lat'] as num).toDouble(),
                              (doors.first['lng'] as num).toDouble()),
                          16.5,
                        ),
                      );
                    },
                    leading: CircleAvatar(
                      backgroundColor:
                          completedCount == doors.length ? Colors.green : Colors.teal,
                      child: Text('${idx + 1}', style: const TextStyle(color: Colors.white)),
                    ),
                    title: Text(aptName, style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                        '${doors.length} Doors • ${aptLiters.toStringAsFixed(1)} L • Done: $completedCount/${doors.length}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Turn-by-Turn Navigation',
                          icon: const Icon(Icons.directions, color: Colors.teal),
                          onPressed: () => _launchTurnByTurnNavigation(
                              (doors.first['lat'] as num).toDouble(),
                              (doors.first['lng'] as num).toDouble()),
                        ),
                        ElevatedButton(
                          onPressed: () => _openApartmentBottomSheet(aptName),
                          child: const Text('Doors'),
                        ),
                      ],
                    ),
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
EOF


# ==============================================================================
# FILE 7/9: lib/modules/admin_billing/customers_screen.dart
# ==============================================================================
cat << 'EOF' > lib/modules/admin_billing/customers_screen.dart
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import '../../core/database/app_database.dart';

class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  List<Map<String, dynamic>> _customers = [];
  List<Map<String, dynamic>> _activeOverrides = [];
  String _searchQuery = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadCustomers();
  }

  Future<void> _loadCustomers() async {
    setState(() => _loading = true);
    final db = await AppDatabase.instance.database;
    final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());

    final custRows = await db.query(
      'customers',
      orderBy: 'apartment_name ASC, floor_no DESC, door_no ASC',
    );
    final overrideRows = await db.rawQuery('''
      SELECT o.*, c.name as customer_name, c.door_no, c.apartment_name
      FROM order_overrides o
      JOIN customers c ON o.customer_id = c.id
      WHERE o.end_date >= ?
      ORDER BY o.start_date ASC
    ''', [todayStr]);

    setState(() {
      _customers = custRows.map((e) => Map<String, dynamic>.from(e)).toList();
      _activeOverrides = overrideRows.map((e) => Map<String, dynamic>.from(e)).toList();
      _loading = false;
    });
  }

  void _showAddCustomerDialog() {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final aptCtrl = TextEditingController();
    final blockCtrl = TextEditingController();
    final floorCtrl = TextEditingController(text: '1');
    final doorCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1.0');
    final rateCtrl = TextEditingController(text: '90');
    final latCtrl = TextEditingController();
    final lngCtrl = TextEditingController();

    String planType = 'GLASS';
    int billingDay = 1;
    bool fetchingGps = false;

    final Map<String, Map<String, double>> savedBuildingPins = {};
    for (final c in _customers) {
      savedBuildingPins[c['apartment_name'].toString()] = {
        'lat': (c['lat'] as num).toDouble(),
        'lng': (c['lng'] as num).toDouble(),
      };
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Add New Subscriber'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Customer Name *'),
                ),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'WhatsApp Number (10 digits) *'),
                ),
                const SizedBox(height: 10),
                if (savedBuildingPins.isNotEmpty)
                  DropdownButtonFormField<String>(
                    decoration: const InputDecoration(
                      labelText: 'Reuse Saved Apartment Pin (Optional)',
                      isDense: true,
                    ),
                    items: savedBuildingPins.keys
                        .map((apt) => DropdownMenuItem(value: apt, child: Text(apt)))
                        .toList(),
                    onChanged: (selectedApt) {
                      if (selectedApt != null) {
                        setDialogState(() {
                          aptCtrl.text = selectedApt;
                          latCtrl.text = savedBuildingPins[selectedApt]!['lat'].toString();
                          lngCtrl.text = savedBuildingPins[selectedApt]!['lng'].toString();
                        });
                      }
                    },
                  ),
                TextField(
                  controller: aptCtrl,
                  decoration: const InputDecoration(labelText: 'Apartment / Street Name *'),
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: blockCtrl,
                        decoration: const InputDecoration(labelText: 'Block/Tower'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: floorCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Floor No'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: doorCtrl,
                        decoration: const InputDecoration(labelText: 'Door No *'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'GLASS', label: Text('🥛 Glass Bottle')),
                    ButtonSegment(value: 'PACKET', label: Text('📦 Packet')),
                  ],
                  selected: {planType},
                  onSelectionChanged: (val) {
                    setDialogState(() {
                      planType = val.first;
                      rateCtrl.text = planType == 'GLASS' ? '90' : '75';
                    });
                  },
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: qtyCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Daily Qty (L)'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: rateCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Rate (₹/L)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  value: billingDay,
                  decoration: const InputDecoration(labelText: 'Monthly Billing Date (1st–10th)'),
                  items: List.generate(
                    10,
                    (i) => DropdownMenuItem(value: i + 1, child: Text('${i + 1}th of every month')),
                  ),
                  onChanged: (v) => setDialogState(() => billingDay = v ?? 1),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: latCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Latitude', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: TextField(
                        controller: lngCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Longitude', isDense: true),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Capture Current GPS Pin',
                      icon: fetchingGps
                          ? const SizedBox(
                              width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.my_location, color: Colors.teal),
                      onPressed: () async {
                        setDialogState(() => fetchingGps = true);
                        try {
                          LocationPermission perm = await Geolocator.checkPermission();
                          if (perm == LocationPermission.denied) {
                            perm = await Geolocator.requestPermission();
                          }
                          final pos = await Geolocator.getCurrentPosition();
                          setDialogState(() {
                            latCtrl.text = pos.latitude.toStringAsFixed(6);
                            lngCtrl.text = pos.longitude.toStringAsFixed(6);
                          });
                        } catch (_) {}
                        setDialogState(() => fetchingGps = false);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty ||
                    phoneCtrl.text.trim().isEmpty ||
                    aptCtrl.text.trim().isEmpty ||
                    doorCtrl.text.trim().isEmpty) {
                  return;
                }
                final db = await AppDatabase.instance.database;
                await db.insert('customers', {
                  'name': nameCtrl.text.trim(),
                  'phone': phoneCtrl.text.trim(),
                  'apartment_name': aptCtrl.text.trim(),
                  'block_name': blockCtrl.text.trim(),
                  'floor_no': int.tryParse(floorCtrl.text.trim()) ?? 0,
                  'door_no': doorCtrl.text.trim(),
                  'lat': double.tryParse(latCtrl.text.trim()) ?? 17.3850,
                  'lng': double.tryParse(lngCtrl.text.trim()) ?? 78.4867,
                  'plan_type': planType,
                  'rate_per_liter': double.tryParse(rateCtrl.text.trim()) ?? 90.0,
                  'daily_qty': double.tryParse(qtyCtrl.text.trim()) ?? 1.0,
                  'billing_day': billingDay,
                  'pending_glass_bottles': 0,
                  'running_balance': 0.0,
                  'is_active': 1,
                });
                if (ctx.mounted) Navigator.pop(ctx);
                _loadCustomers();
              },
              child: const Text('Save Customer'),
            ),
          ],
        ),
      ),
    );
  }

  void _showWhatsAppOverrideDialog(Map<String, dynamic> customer) {
    String overrideType = 'PAUSE';
    DateTime startDate = DateTime.now().add(const Duration(days: 1));
    DateTime endDate = DateTime.now().add(const Duration(days: 1));
    final extraQtyCtrl = TextEditingController(text: '1.0');

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('WhatsApp Update: ${customer['name']}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'PAUSE', label: Text('⏸ Vacation Pause')),
                  ButtonSegment(value: 'EXTRA', label: Text('➕ Extra Milk')),
                ],
                selected: {overrideType},
                onSelectionChanged: (val) => setDialogState(() => overrideType = val.first),
              ),
              const SizedBox(height: 14),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('From Date'),
                trailing: OutlinedButton(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: startDate,
                      firstDate: DateTime.now(),
                      lastDate: DateTime.now().add(const Duration(days: 90)),
                    );
                    if (picked != null) {
                      setDialogState(() {
                        startDate = picked;
                        if (endDate.isBefore(startDate)) endDate = startDate;
                      });
                    }
                  },
                  child: Text(DateFormat('dd MMM yyyy').format(startDate)),
                ),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('To Date'),
                trailing: OutlinedButton(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: endDate,
                      firstDate: startDate,
                      lastDate: DateTime.now().add(const Duration(days: 90)),
                    );
                    if (picked != null) setDialogState(() => endDate = picked);
                  },
                  child: Text(DateFormat('dd MMM yyyy').format(endDate)),
                ),
              ),
              if (overrideType == 'EXTRA')
                TextField(
                  controller: extraQtyCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Extra Milk Quantity per Day (Liters)',
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                final db = await AppDatabase.instance.database;
                await db.insert('order_overrides', {
                  'customer_id': customer['id'],
                  'start_date': DateFormat('yyyy-MM-dd').format(startDate),
                  'end_date': DateFormat('yyyy-MM-dd').format(endDate),
                  'override_type': overrideType,
                  'extra_qty': overrideType == 'EXTRA'
                      ? (double.tryParse(extraQtyCtrl.text) ?? 0.5)
                      : 0.0,
                });
                if (ctx.mounted) Navigator.pop(ctx);
                _loadCustomers();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        overrideType == 'PAUSE'
                            ? 'Paused ${customer['name']} from ${DateFormat('dd MMM').format(startDate)} to ${DateFormat('dd MMM').format(endDate)}'
                            : 'Added +${extraQtyCtrl.text}L extra for ${customer['name']}',
                      ),
                    ),
                  );
                }
              },
              child: const Text('Apply Update'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final isBefore10Pm = now.hour < 22;

    final filtered = _customers.where((c) {
      final q = _searchQuery.toLowerCase();
      return c['name'].toString().toLowerCase().contains(q) ||
          c['apartment_name'].toString().toLowerCase().contains(q) ||
          c['door_no'].toString().toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Subscribers & WhatsApp Orders'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddCustomerDialog,
        icon: const Icon(Icons.person_add),
        label: const Text('Add Customer'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  color: isBefore10Pm ? Colors.teal.shade50 : Colors.amber.shade100,
                  child: Row(
                    children: [
                      Icon(
                        isBefore10Pm ? Icons.schedule : Icons.lock_clock,
                        color: isBefore10Pm ? Colors.teal.shade800 : Colors.deepOrange,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          isBefore10Pm
                              ? 'Window Open (Closes 10:00 PM): WhatsApp pauses/extras apply to tomorrow’s route.'
                              : 'Past 10:00 PM Cut-Off: Tomorrow’s manifest is locked. New updates apply from day after.',
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: TextField(
                    decoration: InputDecoration(
                      hintText: 'Search customer, apartment, or door number...',
                      prefixIcon: const Icon(Icons.search),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      isDense: true,
                    ),
                    onChanged: (v) => setState(() => _searchQuery = v),
                  ),
                ),
                if (_activeOverrides.isNotEmpty)
                  SizedBox(
                    height: 44,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      itemCount: _activeOverrides.length,
                      itemBuilder: (_, i) {
                        final ov = _activeOverrides[i];
                        final isPause = ov['override_type'] == 'PAUSE';
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Chip(
                            backgroundColor: isPause ? Colors.orange.shade50 : Colors.blue.shade50,
                            label: Text(
                              '${isPause ? "⏸" : "➕"} ${ov['customer_name']} (${ov['start_date']} → ${ov['end_date']})',
                              style: const TextStyle(fontSize: 12),
                            ),
                            onDeleted: () async {
                              final db = await AppDatabase.instance.database;
                              await db.delete('order_overrides',
                                  where: 'id = ?', whereArgs: [ov['id']]);
                              _loadCustomers();
                            },
                          ),
                        );
                      },
                    ),
                  ),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 80),
                    itemCount: filtered.length,
                    itemBuilder: (_, idx) {
                      final c = filtered[idx];
                      final isGlass = c['plan_type'] == 'GLASS';
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: isGlass ? Colors.indigo.shade100 : Colors.brown.shade100,
                            child: Text(isGlass ? '🥛' : '📦'),
                          ),
                          title: Text(
                            '${c['name']} (${c['door_no']})',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(
                            '${c['apartment_name']} • Floor ${c['floor_no']}\n'
                            '${c['daily_qty']}L ${isGlass ? "Glass" : "Packet"} @ ₹${c['rate_per_liter']}/L • Bill Day: ${c['billing_day']}th',
                          ),
                          isThreeLine: true,
                          trailing: ElevatedButton.icon(
                            onPressed: () => _showWhatsAppOverrideDialog(c),
                            icon: const Icon(Icons.edit_calendar, size: 16),
                            label: const Text('Pause/Extra'),
                          ),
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
EOF


# ==============================================================================
# FILE 8/9: lib/modules/admin_billing/billing_profit_screen.dart
# ==============================================================================
cat << 'EOF' > lib/modules/admin_billing/billing_profit_screen.dart
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/database/app_database.dart';
import '../../core/services/dairy_engine.dart';

class BillingProfitScreen extends StatefulWidget {
  const BillingProfitScreen({super.key});

  @override
  State<BillingProfitScreen> createState() => _BillingProfitScreenState();
}

class _BillingProfitScreenState extends State<BillingProfitScreen> {
  List<Map<String, dynamic>> _customers = [];
  int? _selectedBillingDay;
  double _monthlyRevenue = 0.0;
  double _monthlyFarmCost = 0.0;
  double _totalPendingDues = 0.0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadBillingAndProfit();
  }

  Future<void> _loadBillingAndProfit() async {
    setState(() => _loading = true);
    final db = await AppDatabase.instance.database;
    final monthPrefix = DateFormat('yyyy-MM').format(DateTime.now());

    final custRows = await db.query(
      'customers',
      where: 'is_active = 1',
      orderBy: 'billing_day ASC, running_balance DESC',
    );

    double pendingSum = 0.0;
    for (final c in custRows) {
      pendingSum += (c['running_balance'] as num).toDouble();
    }

    final revRows = await db.rawQuery('''
      SELECT SUM(billed_amount) as rev
      FROM delivery_manifest
      WHERE delivery_date LIKE ? AND status = 'DELIVERED'
    ''', ['$monthPrefix%']);
    final deliveredRev = (revRows.first['rev'] as num?)?.toDouble() ?? 0.0;

    final costRows = await db.rawQuery('''
      SELECT SUM(e.qty_used_kg * f.cost_per_kg) as feed_cost,
             SUM(e.other_cost_inr) as other_cost
      FROM daily_farm_expenses e
      LEFT JOIN fodder_inventory f ON e.fodder_id = f.id
      WHERE e.expense_date LIKE ?
    ''', ['$monthPrefix%']);
    final feedCost = (costRows.first['feed_cost'] as num?)?.toDouble() ?? 0.0;
    final otherCost = (costRows.first['other_cost'] as num?)?.toDouble() ?? 0.0;

    setState(() {
      _customers = custRows.map((e) => Map<String, dynamic>.from(e)).toList();
      _totalPendingDues = pendingSum;
      _monthlyRevenue = deliveredRev > 0 ? deliveredRev : pendingSum;
      _monthlyFarmCost = feedCost + otherCost;
      _loading = false;
    });
  }

  Future<void> _sendItemizedWhatsAppBill(Map<String, dynamic> customer) async {
    final db = await AppDatabase.instance.database;
    final cid = customer['id'];

    final stats = await db.rawQuery('''
      SELECT
        SUM(CASE WHEN status = 'DELIVERED' THEN 1 ELSE 0 END) as delivered_days,
        SUM(CASE WHEN status = 'DELIVERED' THEN scheduled_qty ELSE 0 END) as regular_liters,
        SUM(CASE WHEN status = 'DELIVERED' THEN extra_qty ELSE 0 END) as extra_liters,
        SUM(CASE WHEN status IN ('PAUSED', 'LOCKED') THEN 1 ELSE 0 END) as skipped_days
      FROM delivery_manifest
      WHERE customer_id = ?
    ''', [cid]);

    final row = stats.first;
    final deliveredDays = (row['delivered_days'] as num?)?.toInt() ?? 0;
    final regularLiters = (row['regular_liters'] as num?)?.toDouble() ?? 0.0;
    final extraLiters = (row['extra_liters'] as num?)?.toDouble() ?? 0.0;
    final skippedDays = (row['skipped_days'] as num?)?.toInt() ?? 0;

    final planName = customer['plan_type'] == 'GLASS' ? 'Glass Bottle' : 'Packet';
    final rate = customer['rate_per_liter'];
    final balance = (customer['running_balance'] as num).toDouble();
    final bottles = customer['pending_glass_bottles'];
    final dueDay = customer['billing_day'];

    final message = deliveredDays > 0
        ? '''
Namaste ${customer['name']},
Your Milk Bill (Due Date: ${dueDay}th of month):
• Plan: $planName @ ₹$rate/L
• Delivered: $deliveredDays Days (${regularLiters.toStringAsFixed(1)} L)
• Extra Milk Added: ${extraLiters.toStringAsFixed(1)} L
• Paused / Door Locked Days: $skippedDays Days (Not Billed)
• Total Payable: ₹${balance.toStringAsFixed(0)}
• Pending Glass Bottles with you: $bottles Bottles

Pay via UPI: ${DairyEngine.ownerUpiId}
Thank you!'''
        : DairyEngine.buildMonthlyBillText(customer);

    await DairyEngine.sendWhatsAppMessage(
      phone: customer['phone'].toString(),
      message: message,
    );
  }

  void _showRecordPaymentDialog(Map<String, dynamic> customer) {
    final currentDue = (customer['running_balance'] as num).toDouble();
    final amountCtrl = TextEditingController(text: currentDue.toStringAsFixed(0));
    String mode = 'UPI';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Receive Payment: ${customer['name']}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Current Balance Due: ₹${currentDue.toStringAsFixed(0)}',
                style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.teal),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: amountCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Amount Received (₹)'),
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'UPI', label: Text('📲 UPI')),
                  ButtonSegment(value: 'CASH', label: Text('💵 Cash')),
                ],
                selected: {mode},
                onSelectionChanged: (v) => setDialogState(() => mode = v.first),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                final paid = double.tryParse(amountCtrl.text) ?? 0.0;
                if (paid <= 0) return;
                final db = await AppDatabase.instance.database;

                await db.insert('payments', {
                  'customer_id': customer['id'],
                  'payment_date': DateFormat('yyyy-MM-dd').format(DateTime.now()),
                  'amount': paid,
                  'mode': mode,
                });

                await db.rawUpdate('''
                  UPDATE customers
                  SET running_balance = MAX(0, running_balance - ?)
                  WHERE id = ?
                ''', [paid, customer['id']]);

                if (ctx.mounted) Navigator.pop(ctx);
                _loadBillingAndProfit();
              },
              child: const Text('Save Payment'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final netProfit = _monthlyRevenue - _monthlyFarmCost;
    final todayDay = DateTime.now().day;

    final visibleCustomers = _selectedBillingDay == null
        ? _customers
        : _customers.where((c) => c['billing_day'] == _selectedBillingDay).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('1st–10th Billing & Profit')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Container(
                  margin: const EdgeInsets.all(12),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.teal.shade900,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'THIS MONTH NET PROFIT & COLLECTIONS',
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Net Profit: ₹${netProfit.toStringAsFixed(0)}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.amber.shade700,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              'Dues: ₹${_totalPendingDues.toStringAsFixed(0)}',
                              style: const TextStyle(
                                  color: Colors.white, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Delivery Value: ₹${_monthlyRevenue.toStringAsFixed(0)}  •  '
                        'Farm Feed/OpEx: ₹${_monthlyFarmCost.toStringAsFixed(0)}',
                        style: const TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: const Text('All (1st–10th)'),
                          selected: _selectedBillingDay == null,
                          onSelected: (_) => setState(() => _selectedBillingDay = null),
                        ),
                      ),
                      ...List.generate(10, (i) {
                        final day = i + 1;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text('${day}th'),
                            selected: _selectedBillingDay == day,
                            onSelected: (_) => setState(() => _selectedBillingDay = day),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
                    itemCount: visibleCustomers.length,
                    itemBuilder: (_, idx) {
                      final c = visibleCustomers[idx];
                      final due = (c['running_balance'] as num).toDouble();
                      final dueDay = c['billing_day'] as int;
                      final isOverdue = due > 0 && todayDay > dueDay && todayDay <= 15;

                      return Card(
                        color: isOverdue ? Colors.red.shade50 : null,
                        margin: const EdgeInsets.only(bottom: 10),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${c['name']} • ${c['apartment_name']} (${c['door_no']})',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold, fontSize: 15),
                                    ),
                                  ),
                                  Text(
                                    '₹${due.toStringAsFixed(0)}',
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                      color: due > 0 ? Colors.red.shade700 : Colors.green.shade700,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Due Date: ${dueDay}th of month  •  '
                                '${c['plan_type'] == 'GLASS' ? 'Glass Bottles Held: ${c['pending_glass_bottles']}' : 'Packet Plan'}',
                                style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: () => _sendItemizedWhatsAppBill(c),
                                    icon: const Icon(Icons.chat, size: 16, color: Colors.green),
                                    label: const Text('WhatsApp Bill'),
                                  ),
                                  const SizedBox(width: 8),
                                  ElevatedButton.icon(
                                    onPressed: () => _showRecordPaymentDialog(c),
                                    icon: const Icon(Icons.payments, size: 16),
                                    label: const Text('Receive Pay'),
                                  ),
                                ],
                              ),
                            ],
                          ),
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
EOF


# ==============================================================================
# FILE 9/9: lib/main.dart
# ==============================================================================
cat << 'EOF' > lib/main.dart
import 'package:flutter/material.dart';
import 'core/services/backup_service.dart';
import 'core/services/dairy_engine.dart';
import 'core/services/notification_service.dart';
import 'modules/admin_billing/billing_profit_screen.dart';
import 'modules/admin_billing/customers_screen.dart';
import 'modules/delivery_route/delivery_route_screen.dart';
import 'modules/farm_supply/farm_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.init();
  runApp(const MilkMasterApp());
}

class MilkMasterApp extends StatelessWidget {
  const MilkMasterApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MilkMaster Solo',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
      home: const UnifiedHomeShell(),
    );
  }
}

class UnifiedHomeShell extends StatefulWidget {
  const UnifiedHomeShell({super.key});

  @override
  State<UnifiedHomeShell> createState() => _UnifiedHomeShellState();
}

class _UnifiedHomeShellState extends State<UnifiedHomeShell> {
  int _tabIndex = 0;

  final List<Widget> _screens = const [
    CommandDashboardScreen(),
    FarmScreen(),
    DeliveryRouteScreen(),
    CustomersScreen(),
    BillingProfitScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _screens[_tabIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.dashboard), label: '10PM Lock'),
          NavigationDestination(icon: Icon(Icons.agriculture), label: 'Farm'),
          NavigationDestination(icon: Icon(Icons.map), label: 'Route'),
          NavigationDestination(icon: Icon(Icons.people), label: 'Orders'),
          NavigationDestination(icon: Icon(Icons.receipt_long), label: 'Billing'),
        ],
      ),
    );
  }
}

class CommandDashboardScreen extends StatefulWidget {
  const CommandDashboardScreen({super.key});

  @override
  State<CommandDashboardScreen> createState() => _CommandDashboardScreenState();
}

class _CommandDashboardScreenState extends State<CommandDashboardScreen> {
  double _bufferLiters = 3.0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tomorrow Milk Forecast'),
        actions: [
          IconButton(
            tooltip: 'Backup / Restore Database',
            icon: const Icon(Icons.cloud_sync, color: Colors.teal),
            onPressed: () => BackupService.showBackupRestoreSheet(
              context,
              onRestored: () => setState(() {}),
            ),
          ),
          IconButton(
            tooltip: 'Test 9:30 PM Reminder Notification',
            icon: const Icon(Icons.notifications_active, color: Colors.teal),
            onPressed: () async {
              await NotificationService.sendTestReminderNow();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Daily 9:30 PM reminder is active! Sent test alert.'),
                  ),
                );
              }
            },
          ),
        ],
      ),
      body: FutureBuilder<TomorrowForecast>(
        future: DairyEngine.generateTomorrowManifest(bufferLiters: _bufferLiters),
        builder: (context, snapshot) {
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final f = snapshot.data!;

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                color: f.isShortage ? Colors.red.shade100 : Colors.green.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        f.isShortage
                            ? '⚠️ SHORTAGE ALERT: Need ${f.shortageLiters.toStringAsFixed(1)} L Extra'
                            : '✅ SUPPLY ON TRACK (10:00 PM Lock Active)',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      const SizedBox(height: 8),
                      Text(
                          'Total Required (with ${f.bufferLiters.toStringAsFixed(1)}L buffer): ${f.totalRequiredLiters.toStringAsFixed(1)} L'),
                      Text('7-Day Avg Net Buffalo Supply: ${f.sevenDayAvgSupply.toStringAsFixed(1)} L'),
                      const SizedBox(height: 6),
                      Text(
                        '🔔 Daily WhatsApp check reminder set for 9:30 PM',
                        style: TextStyle(fontSize: 12, color: Colors.teal.shade800),
                      ),
                    ],
                  ),
                ),
              ),
              if (f.returningCustomers.isNotEmpty) ...[
                const SizedBox(height: 12),
                Card(
                  color: Colors.amber.shade50,
                  shape: RoundedRectangleBorder(
                    side: BorderSide(color: Colors.amber.shade700, width: 1.2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '🔄 Pause Ending Today — Confirm Return (Auto-Resumes if Ignored)',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                        const SizedBox(height: 8),
                        ...f.returningCustomers.map((rc) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${rc['name']} (${rc['door_no']}) • ${rc['daily_qty']}L resuming ${rc['resume_date']}',
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () async {
                                      await DairyEngine.extendCustomerPause(
                                          rc['override_id'] as int, 1);
                                      setState(() {});
                                    },
                                    child: const Text('+1d Pause'),
                                  ),
                                  ElevatedButton(
                                    onPressed: () async {
                                      await DairyEngine.confirmCustomerReturned(
                                          rc['override_id'] as int);
                                      setState(() {});
                                    },
                                    child: const Text('Arrived'),
                                  ),
                                ],
                              ),
                            )),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Safety Buffer Milk (Liters):',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: () => setState(() =>
                                _bufferLiters = (_bufferLiters - 0.5).clamp(0.0, 20.0)),
                          ),
                          Text('${_bufferLiters.toStringAsFixed(1)} L',
                              style: const TextStyle(fontWeight: FontWeight.bold)),
                          IconButton(
                            icon: const Icon(Icons.add_circle_outline),
                            onPressed: () => setState(() =>
                                _bufferLiters = (_bufferLiters + 0.5).clamp(0.0, 20.0)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.local_drink, color: Colors.indigo, size: 32),
                  title: Text('Glass Bottles Prep: ${f.glassLiters.toStringAsFixed(1)} L'),
                  subtitle: Text(
                      'Fill ${f.glass1LBottles} x 1L Bottles  +  ${f.glass500MlBottles} x 500ml Bottles'),
                ),
              ),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.inventory_2, color: Colors.brown, size: 32),
                  title: Text('Packets Prep: ${f.packetLiters.toStringAsFixed(1)} L'),
                  subtitle: Text(
                      'Pack ${f.packet1LCount} x 1L Packets  +  ${f.packet500MlCount} x 500ml Packets'),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
EOF


# ==============================================================================
# 4. Set minSdk = 23 and Patch AndroidManifest.xml
# ==============================================================================
python3 - << 'PYEOF'
import os, re

for p in ["android/app/build.gradle", "android/app/build.gradle.kts"]:
    if os.path.exists(p):
        with open(p, "r", encoding="utf-8") as f:
            txt = f.read()
        txt = re.sub(
            r'minSdk(?:Version)?\s*[=]?\s*(?:flutter\.minSdkVersion|\d+)',
            lambda m: "minSdk = 23" if p.endswith(".kts") else "minSdkVersion 23",
            txt
        )
        with open(p, "w", encoding="utf-8") as f:
            f.write(txt)
        print(f"Updated minSdk to 23 in {p}")

manifest_path = "android/app/src/main/AndroidManifest.xml"
if os.path.exists(manifest_path):
    with open(manifest_path, "r", encoding="utf-8") as f:
        xml = f.read()

    permissions = """    <uses-permission android:name="android.permission.INTERNET" />
    <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />
    <uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" />
    <uses-permission android:name="android.permission.NFC" />
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED" />
    <uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM" />
"""

    app_entries = """        <meta-data
            android:name="com.google.android.geo.API_KEY"
            android:value="YOUR_GOOGLE_MAPS_API_KEY" />
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
            </intent-filter>
        </receiver>
"""

    if "android.permission.NFC" not in xml:
        xml = xml.replace("<application", permissions + "    <application", 1)
    if "com.google.android.geo.API_KEY" not in xml:
        xml = xml.replace("</application>", app_entries + "    </application>", 1)

    with open(manifest_path, "w", encoding="utf-8") as f:
        f.write(xml)
    print("AndroidManifest.xml updated successfully.")
PYEOF

echo "✅ All 9 Dart files, packages, minSdk=23, and AndroidManifest permissions are ready!"
echo "Next: set your UPI ID in lib/core/services/dairy_engine.dart and Google Maps API key in android/app/src/main/AndroidManifest.xml, then run: flutter build apk --release"
