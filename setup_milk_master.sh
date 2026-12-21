#!/bin/bash
set -e

echo "Creating MilkMaster Flutter project..."
rm -rf milk_master
flutter create milk_master
cd milk_master

cat << 'EOF' > pubspec.yaml
name: milk_master
description: Solo Dairy Farm & Milk Delivery Manager
publish_to: 'none'
version: 1.0.0+1

environment:
  sdk: '>=3.4.0 <4.0.0'

dependencies:
  flutter:
    sdk: flutter
  sqflite: ^2.4.1
  path: ^1.9.0
  flutter_map: ^7.0.2
  latlong2: ^0.9.1
  geolocator: ^13.0.2
  url_launcher: ^6.3.1
  shared_preferences: ^2.3.5
  image_picker: ^1.1.2
  share_plus: ^10.1.3
  intl: ^0.19.0

dev_dependencies:
  flutter_test:
    sdk: flutter
  flutter_lints: ^4.0.0

flutter:
  uses-material-design: true
EOF

# Add Android permissions (GPS, Internet) and WhatsApp queries
sed -i 's|<application|<uses-permission android:name="android.permission.INTERNET" />\n    <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />\n    <uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" />\n    <application|' android/app/src/main/AndroidManifest.xml
sed -i 's|</manifest>|    <queries>\n        <intent>\n            <action android:name="android.intent.action.VIEW" />\n            <data android:scheme="https" />\n        </intent>\n        <intent>\n            <action android:name="android.intent.action.VIEW" />\n            <data android:scheme="whatsapp" />\n        </intent>\n    </queries>\n</manifest>|' android/app/src/main/AndroidManifest.xml

mkdir -p lib/db lib/screens

cat << 'EOF' > lib/db/database_helper.dart
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;

  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('milk_master.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);
    return await openDatabase(path, version: 1, onCreate: _createDB);
  }

  Future _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE customers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        phone TEXT NOT NULL,
        address TEXT,
        plan_type TEXT DEFAULT 'Glass Bottle',
        daily_liters REAL DEFAULT 1.0,
        rate_per_liter REAL DEFAULT 80.0,
        bottles_held INTEGER DEFAULT 0,
        lat REAL,
        lng REAL,
        status TEXT DEFAULT 'Pending'
      )
    ''');

    await db.execute('''
      CREATE TABLE farm_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        date TEXT NOT NULL,
        category TEXT NOT NULL,
        title TEXT NOT NULL,
        amount REAL DEFAULT 0.0,
        liters REAL DEFAULT 0.0
      )
    ''');
  }

  // Customers
  Future<List>> getCustomers() async {
    final db = await instance.database;
    return await db.query('customers', orderBy: 'id DESC');
  }

  Future<int> insertCustomer(Map<String, dynamic> row) async {
    final db = await instance.database;
    return await db.insert('customers', row);
  }

  Future<int> updateCustomer(int id, Map<String, dynamic> row) async {
    final db = await instance.database;
    return await db.update('customers', row, where: 'id = ?', whereArgs: [id]);
  }

  Future<int> deleteCustomer(int id) async {
    final db = await instance.database;
    return await db.delete('customers', where: 'id = ?', whereArgs: [id]);
  }

  // Farm Logs (Milk Yield & Expenses)
  Future<List>> getFarmLogs() async {
    final db = await instance.database;
    return await db.query('farm_logs', orderBy: 'id DESC');
  }

  Future<int> insertFarmLog(Map<String, dynamic> row) async {
    final db = await instance.database;
    return await db.insert('farm_logs', row);
  }
}
EOF

cat << 'EOF' > lib/screens/route_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import '../db/database_helper.dart';

class RouteScreen extends StatefulWidget {
  const RouteScreen({super.key});

  @override
  State<RouteScreen> createState() => _RouteScreenState();
}

class _RouteScreenState extends State<RouteScreen> {
  final MapController _mapController = MapController();
  LatLng _myLocation = const LatLng(17.3850, 78.4867); // Default Hyderabad
  bool _hasGps = false;
  bool _loadingGps = false;
  List> _customers = [];

  @override
  void initState() {
    super.initState();
    _loadCustomers();
    _locateMe();
  }

  Future<void> _loadCustomers() async {
    final data = await DatabaseHelper.instance.getCustomers();
    if (mounted) setState(() => _customers = data);
  }

  Future<void> _locateMe() async {
    setState(() => _loadingGps = true);
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        _showMsg('Please turn on GPS / Location on your phone.');
        setState(() => _loadingGps = false);
        return;
      }
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        _showMsg('Location permission denied.');
        setState(() => _loadingGps = false);
        return;
      }

      Position pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      );
      if (mounted) {
        setState(() {
          _myLocation = LatLng(pos.latitude, pos.longitude);
          _hasGps = true;
          _loadingGps = false;
        });
        _mapController.move(_myLocation, 16.0);
      }
    } catch (e) {
      _showMsg('Could not get GPS: $e');
      if (mounted) setState(() => _loadingGps = false);
    }
  }

  void _showMsg(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _assignLocationToCustomer(Map<String, dynamic> customer) async {
    await _locateMe();
    if (!_hasGps) return;
    await DatabaseHelper.instance.updateCustomer(customer['id'], {
      'lat': _myLocation.latitude,
      'lng': _myLocation.longitude,
    });
    _showMsg('Saved your current GPS location for ${customer['name']}!');
    _loadCustomers();
  }

  void _showAddDeliveryHereDialog() async {
    await _locateMe();
    if (!mounted) return;

    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final addressCtrl = TextEditingController();
    final litersCtrl = TextEditingController(text: '1.0');
    final rateCtrl = TextEditingController(text: '80');
    String planType = 'Glass Bottle';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Add Delivery at My Location'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _hasGps
                      ? 'GPS Locked automatically (No typing needed)'
                      : 'Waiting for GPS...',
                  style: TextStyle(
                    fontSize: 12,
                    color: _hasGps ? Colors.green : Colors.orange,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Customer Name')),
                TextField(controller: phoneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'WhatsApp Number (e.g. 9876543210)')),
                TextField(controller: addressCtrl, decoration: const InputDecoration(labelText: 'Flat / Door / Floor')),
                Row(
                  children: [
                    Expanded(child: TextField(controller: litersCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Liters/Day'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: rateCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Rate (₹/L)'))),
                  ],
                ),
                DropdownButton<String>(
                  value: planType,
                  isExpanded: true,
                  items: ['Glass Bottle', 'Packet']
                      .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                      .toList(),
                  onChanged: (v) => setDialogState(() => planType = v!),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
                await DatabaseHelper.instance.insertCustomer({
                  'name': nameCtrl.text.trim(),
                  'phone': phoneCtrl.text.trim(),
                  'address': addressCtrl.text.trim(),
                  'plan_type': planType,
                  'daily_liters': double.tryParse(litersCtrl.text) ?? 1.0,
                  'rate_per_liter': double.tryParse(rateCtrl.text) ?? 80.0,
                  'bottles_held': 0,
                  'lat': _myLocation.latitude,
                  'lng': _myLocation.longitude,
                  'status': 'Pending',
                });
                if (ctx.mounted) Navigator.pop(ctx);
                _loadCustomers();
                _showMsg('Added ${nameCtrl.text.trim()} at your current location!');
              },
              child: const Text('Save Here'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final markers = <Marker>[
      Marker(
        point: _myLocation,
        width: 44,
        height: 44,
        child: const Icon(Icons.my_location, color: Colors.blue, size: 32),
      ),
    ];

    for (var c in _customers) {
      if (c['lat'] != null && c['lng'] != null) {
        markers.add(
          Marker(
            point: LatLng(c['lat'], c['lng']),
            width: 44,
            height: 44,
            child: Tooltip(
              message: c['name'],
              child: Icon(
                Icons.location_pin,
                color: c['status'] == 'Delivered' ? Colors.green : Colors.red,
                size: 36,
              ),
            ),
          ),
        );
      }
    }

    return Scaffold(
      body: Column(
        children: [
          Expanded(
            flex: 5,
            child: Stack(
              children: [
                FlutterMap(
                  mapController: _mapController,
                  options: MapOptions(
                    initialCenter: _myLocation,
                    initialZoom: 15.0,
                  ),
                  children: [
                    TileLayer(
                      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.example.milk_master',
                    ),
                    MarkerLayer(markers: markers),
                  ],
                ),
                Positioned(
                  right: 12,
                  bottom: 12,
                  child: Column(
                    children: [
                      FloatingActionButton.small(
                        heroTag: 'gps_btn',
                        onPressed: _locateMe,
                        child: _loadingGps
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.gps_fixed),
                      ),
                      const SizedBox(height: 8),
                      FloatingActionButton.extended(
                        heroTag: 'add_here_btn',
                        onPressed: _showAddDeliveryHereDialog,
                        icon: const Icon(Icons.add_location_alt),
                        label: const Text('Add Delivery Here'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 4,
            child: _customers.isEmpty
                ? const Center(child: Text('No deliveries yet. Tap "Add Delivery Here" at a customer door.'))
                : ListView.builder(
                    itemCount: _customers.length,
                    itemBuilder: (ctx, i) {
                      final c = _customers[i];
                      final hasLoc = c['lat'] != null && c['lng'] != null;
                      return Card(
                        margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        child: ListTile(
                          title: Text('${c['name']} (${c['daily_liters']}L ${c['plan_type']})'),
                          subtitle: Text('${c['address'] ?? ''} • ${hasLoc ? "GPS Saved" : "No GPS yet"}'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.pin_drop, color: Colors.blue),
                                tooltip: 'Assign My Current Location',
                                onPressed: () => _assignLocationToCustomer(c),
                              ),
                              IconButton(
                                icon: Icon(
                                  c['status'] == 'Delivered' ? Icons.check_circle : Icons.radio_button_unchecked,
                                  color: c['status'] == 'Delivered' ? Colors.green : Colors.grey,
                                ),
                                onPressed: () async {
                                  final next = c['status'] == 'Delivered' ? 'Pending' : 'Delivered';
                                  await DatabaseHelper.instance.updateCustomer(c['id'], {'status': next});
                                  _loadCustomers();
                                },
                              ),
                            ],
                          ),
                          onTap: () {
                            if (hasLoc) {
                              _mapController.move(LatLng(c['lat'], c['lng']), 17.0);
                            }
                          },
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

cat << 'EOF' > lib/screens/billing_screen.dart
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:share_plus/share_plus.dart';
import '../db/database_helper.dart';

class BillingScreen extends StatefulWidget {
  const BillingScreen({super.key});

  @override
  State<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends State<BillingScreen> {
  List> _customers = [];
  String _upiId = '';
  String _qrPath = '';

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final data = await DatabaseHelper.instance.getCustomers();
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _customers = data;
        _upiId = prefs.getString('upi_id') ?? '';
        _qrPath = prefs.getString('qr_path') ?? '';
      });
    }
  }

  String _buildBillText(Map<String, dynamic> c) {
    final double monthly = (c['daily_liters'] ?? 1.0) * (c['rate_per_liter'] ?? 80.0) * 30;
    final upiLine = _upiId.isNotEmpty ? '\nPay via UPI: $_upiId' : '';
    return 'Hello ${c['name']},\n'
        'Your MilkMaster Monthly Bill:\n'
        'Plan: ${c['daily_liters']}L ${c['plan_type']} @ ₹${c['rate_per_liter']}/L\n'
        'Empty Bottles Held: ${c['bottles_held']}\n'
        'Estimated Monthly Total: ₹${monthly.toStringAsFixed(0)}$upiLine\n'
        'Thank you!';
  }

  Future<void> _sendWhatsAppText(Map<String, dynamic> c) async {
    String phone = (c['phone'] ?? '').toString().replaceAll(RegExp(r'[^0-9]'), '');
    if (phone.length == 10) phone = '91$phone';
    if (phone.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No phone number saved for this customer.')),
      );
      return;
    }

    final text = _buildBillText(c);
    final url = Uri.parse('https://wa.me/$phone?text=${Uri.encodeComponent(text)}');
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } else {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _shareBillWithQr(Map<String, dynamic> c) async {
    final text = _buildBillText(c);
    if (_qrPath.isNotEmpty && File(_qrPath).existsSync()) {
      await Share.shareXFiles([XFile(_qrPath)], text: text);
    } else {
      await Share.share(text);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _customers.isEmpty
          ? const Center(child: Text('No customers yet. Add them from the Route tab.'))
          : ListView.builder(
              padding: const EdgeInsets.all(10),
              itemCount: _customers.length,
              itemBuilder: (ctx, i) {
                final c = _customers[i];
                final double monthly = (c['daily_liters'] ?? 1.0) * (c['rate_per_liter'] ?? 80.0) * 30;
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(c['name'], style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                            Text('₹${monthly.toStringAsFixed(0)}/mo', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.green)),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text('${c['daily_liters']}L ${c['plan_type']} • Phone: ${c['phone']}'),
                        Row(
                          children: [
                            Text('Bottles Held: ${c['bottles_held']}'),
                            IconButton(
                              icon: const Icon(Icons.add_circle_outline, size: 20),
                              onPressed: () async {
                                await DatabaseHelper.instance.updateCustomer(c['id'], {'bottles_held': (c['bottles_held'] ?? 0) + 1});
                                _loadData();
                              },
                            ),
                            IconButton(
                              icon: const Icon(Icons.remove_circle_outline, size: 20),
                              onPressed: () async {
                                final cur = (c['bottles_held'] ?? 0) as int;
                                if (cur > 0) {
                                  await DatabaseHelper.instance.updateCustomer(c['id'], {'bottles_held': cur - 1});
                                  _loadData();
                                }
                              },
                            ),
                          ],
                        ),
                        const Divider(),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () => _sendWhatsAppText(c),
                                icon: const Icon(Icons.chat, size: 18),
                                label: const Text('WhatsApp Bill'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () => _shareBillWithQr(c),
                                icon: const Icon(Icons.qr_code, size: 18),
                                label: const Text('Share + QR'),
                              ),
                            ),
                          ],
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
EOF

cat << 'EOF' > lib/screens/farm_screen.dart
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import '../db/database_helper.dart';

class FarmScreen extends StatefulWidget {
  const FarmScreen({super.key});

  @override
  State<FarmScreen> createState() => _FarmScreenState();
}

class _FarmScreenState extends State<FarmScreen> {
  List> _logs = [];

  @override
  void initState() {
    super.initState();
    _loadLogs();
  }

  Future<void> _loadLogs() async {
    final data = await DatabaseHelper.instance.getFarmLogs();
    if (mounted) setState(() => _logs = data);
  }

  void _addLogDialog() {
    final titleCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final litersCtrl = TextEditingController();
    String category = 'Milk Yield';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Add Farm Entry'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButton<String>(
                value: category,
                isExpanded: true,
                items: ['Milk Yield', 'Fodder / Grass', 'Vet / Medicine', 'Other Expense']
                    .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                    .toList(),
                onChanged: (v) => setDialogState(() => category = v!),
              ),
              TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Note (e.g. Buffalo #1 or Dry Grass)')),
              if (category == 'Milk Yield')
                TextField(controller: litersCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Liters Produced'))
              else
                TextField(controller: amountCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Cost (₹)')),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                await DatabaseHelper.instance.insertFarmLog({
                  'date': DateFormat('dd MMM').format(DateTime.now()),
                  'category': category,
                  'title': titleCtrl.text.trim().isEmpty ? category : titleCtrl.text.trim(),
                  'amount': double.tryParse(amountCtrl.text) ?? 0.0,
                  'liters': double.tryParse(litersCtrl.text) ?? 0.0,
                });
                if (ctx.mounted) Navigator.pop(ctx);
                _loadLogs();
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    double totalLiters = 0;
    double totalExpense = 0;
    for (var l in _logs) {
      totalLiters += (l['liters'] ?? 0.0) as double;
      totalExpense += (l['amount'] ?? 0.0) as double;
    }

    return Scaffold(
      floatingActionButton: FloatingActionButton(
        onPressed: _addLogDialog,
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: Card(
                    color: Colors.green.shade50,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          const Text('Total Milk'),
                          Text('${totalLiters.toStringAsFixed(1)} L', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Card(
                    color: Colors.red.shade50,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          const Text('Total Expenses'),
                          Text('₹${totalExpense.toStringAsFixed(0)}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: _logs.length,
              itemBuilder: (ctx, i) {
                final l = _logs[i];
                final isMilk = l['category'] == 'Milk Yield';
                return ListTile(
                  leading: Icon(isMilk ? Icons.water_drop : Icons.currency_rupee, color: isMilk ? Colors.blue : Colors.red),
                  title: Text(l['title']),
                  subtitle: Text('${l['date']} • ${l['category']}'),
                  trailing: Text(
                    isMilk ? '${l['liters']} L' : '₹${l['amount']}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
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

cat << 'EOF' > lib/screens/settings_screen.dart
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:image_picker/image_picker.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _upiCtrl = TextEditingController();
  String _qrPath = '';

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _upiCtrl.text = prefs.getString('upi_id') ?? '';
        _qrPath = prefs.getString('qr_path') ?? '';
      });
    }
  }

  Future<void> _saveUpi() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('upi_id', _upiCtrl.text.trim());
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('UPI ID saved! It will appear on all bills.')),
      );
    }
  }

  Future<void> _pickQrImage() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery);
    if (picked != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('qr_path', picked.path);
      if (mounted) {
        setState(() => _qrPath = picked.path);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Payment QR code saved! Use "Share + QR" on the Billing tab.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Payment Settings', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          TextField(
            controller: _upiCtrl,
            decoration: const InputDecoration(
              labelText: 'Your UPI ID (e.g. name@ybl or 9876543210@paytm)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          ElevatedButton.icon(
            onPressed: _saveUpi,
            icon: const Icon(Icons.save),
            label: const Text('Save UPI ID'),
          ),
          const SizedBox(height: 24),
          const Text('Payment QR Code for Bills', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          if (_qrPath.isNotEmpty && File(_qrPath).existsSync())
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.file(File(_qrPath), height: 220, fit: BoxFit.contain),
            )
          else
            Container(
              height: 140,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.grey),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Center(child: Text('No QR Code uploaded yet')),
            ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _pickQrImage,
            icon: const Icon(Icons.photo_library),
            label: const Text('Select QR Code from Gallery'),
          ),
        ],
      ),
    );
  }
}
EOF

cat << 'EOF' > lib/main.dart
import 'package:flutter/material.dart';
import 'screens/route_screen.dart';
import 'screens/billing_screen.dart';
import 'screens/farm_screen.dart';
import 'screens/settings_screen.dart';

void main() {
  runApp(const MilkMasterApp());
}

class MilkMasterApp extends StatelessWidget {
  const MilkMasterApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MilkMaster',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: Colors.green,
        useMaterial3: true,
      ),
      home: const HomeTabs(),
    );
  }
}

class HomeTabs extends StatefulWidget {
  const HomeTabs({super.key});

  @override
  State<HomeTabs> createState() => _HomeTabsState();
}

class _HomeTabsState extends State<HomeTabs> {
  int _index = 0;

  final List<Widget> _pages = const [
    RouteScreen(),
    BillingScreen(),
    FarmScreen(),
    SettingsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('MilkMaster')),
      body: _pages[_index],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.map), label: 'Route'),
          NavigationDestination(icon: Icon(Icons.receipt_long), label: 'Billing'),
          NavigationDestination(icon: Icon(Icons.agriculture), label: 'Farm'),
          NavigationDestination(icon: Icon(Icons.settings), label: 'Settings'),
        ],
      ),
    );
  }
}
EOF

flutter pub get
