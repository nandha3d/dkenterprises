import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ThermalPrinterDevice {
  final String name;
  final String address;
  final String transport;
  final bool hasPermission;

  const ThermalPrinterDevice({
    required this.name,
    required this.address,
    required this.transport,
    this.hasPermission = true,
  });
}

class ThermalPrintResult {
  final bool success;
  final String message;

  const ThermalPrintResult({required this.success, required this.message});
}

class ThermalPrinterService {
  static const String channelName = 'com.dkenterprises/thermal_printer';
  static const MethodChannel _defaultChannel = MethodChannel(channelName);

  static const String prefBtAddressKey = 'thermal_bt_address';
  static const String prefBtNameKey = 'thermal_bt_name';
  static const String prefLanIpKey = 'thermal_lan_ip';
  static const String prefLanPortKey = 'thermal_lan_port';
  static const String prefDefaultTransportKey = 'thermal_default_transport';
  static const String prefDefaultFormatKey = 'thermal_default_format';
  static const String prefAutoPrintOnPayKey = 'thermal_auto_print_on_pay';
  static const String prefCopiesKey = 'thermal_default_copies';

  final MethodChannel _channel;

  const ThermalPrinterService({MethodChannel? channel})
      : _channel = channel ?? _defaultChannel;

  Future<({String? btAddress, String? btName, String lanIp, int lanPort})> loadSavedTargets() async {
    final prefs = await SharedPreferences.getInstance();
    return (
      btAddress: prefs.getString(prefBtAddressKey),
      btName: prefs.getString(prefBtNameKey),
      lanIp: prefs.getString(prefLanIpKey) ?? '192.168.1.100',
      lanPort: prefs.getInt(prefLanPortKey) ?? 9100,
    );
  }

  Future<({String transport, String format, bool autoPrintOnPay, int copies, String? btAddress, String? btName, String lanIp, int lanPort})> loadInstantPrintConfig() async {
    final prefs = await SharedPreferences.getInstance();
    return (
      transport: prefs.getString(prefDefaultTransportKey) ?? 'auto',
      format: prefs.getString(prefDefaultFormatKey) ?? '80mm',
      autoPrintOnPay: prefs.getBool(prefAutoPrintOnPayKey) ?? false,
      copies: (prefs.getInt(prefCopiesKey) ?? 1).clamp(1, 5),
      btAddress: prefs.getString(prefBtAddressKey),
      btName: prefs.getString(prefBtNameKey),
      lanIp: prefs.getString(prefLanIpKey) ?? '192.168.1.100',
      lanPort: prefs.getInt(prefLanPortKey) ?? 9100,
    );
  }

  Future<void> saveInstantPrintConfig({
    String? transport,
    String? format,
    bool? autoPrintOnPay,
    int? copies,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (transport != null) await prefs.setString(prefDefaultTransportKey, transport);
    if (format != null) await prefs.setString(prefDefaultFormatKey, format);
    if (autoPrintOnPay != null) await prefs.setBool(prefAutoPrintOnPayKey, autoPrintOnPay);
    if (copies != null) await prefs.setInt(prefCopiesKey, copies.clamp(1, 5));
  }

  /// Dispatches receipt print immediately to the configured default printer with zero modal prompts.
  Future<ThermalPrintResult> instantPrintReceipt({
    required String companyName,
    required String branchName,
    String? gstin,
    required String referenceNo,
    required String tokenNumber,
    required String customerName,
    required String orderType,
    required String paymentMethod,
    required List<({String name, double qty, double unitPrice, String? note})> items,
    double discount = 0,
    double packingCharge = 0,
    double taxAmount = 0,
    required double grandTotal,
  }) async {
    final cfg = await loadInstantPrintConfig();
    final is58 = cfg.format == '58mm';
    final bytes = buildEscPosReceiptBytes(
      companyName: companyName,
      branchName: branchName,
      gstin: gstin,
      referenceNo: referenceNo,
      tokenNumber: tokenNumber,
      customerName: customerName,
      orderType: orderType,
      paymentMethod: paymentMethod,
      items: items,
      discount: discount,
      packingCharge: packingCharge,
      taxAmount: taxAmount,
      grandTotal: grandTotal,
      is58mm: is58,
      copies: cfg.copies,
    );

    if (cfg.transport == 'bluetooth') {
      if (cfg.btAddress == null || cfg.btAddress!.trim().isEmpty) {
        return const ThermalPrintResult(
          success: false,
          message: 'No Bluetooth printer selected. Set one in Print Settings.',
        );
      }
      return printViaBluetooth(address: cfg.btAddress!, bytes: bytes);
    }

    if (cfg.transport == 'usb') {
      return printViaUsb(bytes: bytes);
    }

    if (cfg.transport == 'lan') {
      return printViaLan(ip: cfg.lanIp, port: cfg.lanPort, bytes: bytes);
    }

    if (cfg.transport == 'auto') {
      if (cfg.btAddress != null && cfg.btAddress!.trim().isNotEmpty) {
        return printViaBluetooth(address: cfg.btAddress!, bytes: bytes);
      }
      final usbRes = await printViaUsb(bytes: bytes);
      if (usbRes.success) return usbRes;
      final prefs = await SharedPreferences.getInstance();
      final savedLanIp = prefs.getString(prefLanIpKey)?.trim();
      if (savedLanIp != null && savedLanIp.isNotEmpty) {
        final lanRes = await printViaLan(ip: savedLanIp, port: cfg.lanPort, bytes: bytes);
        if (lanRes.success) return lanRes;
      }
    }

    final html = buildReceiptHtml(
      companyName: companyName,
      branchName: branchName,
      gstin: gstin,
      referenceNo: referenceNo,
      tokenNumber: tokenNumber,
      customerName: customerName,
      orderType: orderType,
      paymentMethod: paymentMethod,
      items: items,
      discount: discount,
      packingCharge: packingCharge,
      taxAmount: taxAmount,
      grandTotal: grandTotal,
      is58mm: is58,
      format: cfg.format,
    );
    return printViaSystem(jobName: referenceNo, html: html, format: cfg.format);
  }

  Future<void> saveBluetoothTarget(ThermalPrinterDevice device) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefBtAddressKey, device.address);
    await prefs.setString(prefBtNameKey, device.name);
  }

  Future<void> saveLanTarget(String ip, int port) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefLanIpKey, ip.trim());
    await prefs.setInt(prefLanPortKey, port);
  }

  Future<bool> _ensureBluetoothPermissions() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    final statuses = await [
      Permission.bluetoothConnect,
      Permission.bluetoothScan,
    ].request();
    final connectStatus = statuses[Permission.bluetoothConnect];
    return connectStatus == null || connectStatus.isGranted || connectStatus.isLimited;
  }

  Future<List<ThermalPrinterDevice>> listBluetoothPrinters() async {
    final granted = await _ensureBluetoothPermissions();
    if (!granted) {
      throw PlatformException(
        code: 'BT_PERMISSION',
        message: 'Bluetooth permission denied. Allow Nearby Devices / Bluetooth in App Settings.',
      );
    }
    final raw = await _channel.invokeListMethod<dynamic>('listBluetoothPrinters');
    if (raw == null) return const [];
    return raw
        .whereType<Map>()
        .map(
          (m) => ThermalPrinterDevice(
            name: (m['name'] ?? 'Paired Printer').toString(),
            address: (m['address'] ?? '').toString(),
            transport: 'bluetooth',
          ),
        )
        .where((d) => d.address.isNotEmpty)
        .toList();
  }

  Future<List<ThermalPrinterDevice>> listUsbPrinters() async {
    final raw = await _channel.invokeListMethod<dynamic>('listUsbPrinters');
    if (raw == null) return const [];
    return raw
        .whereType<Map>()
        .map(
          (m) => ThermalPrinterDevice(
            name: (m['productName'] ?? 'USB Printer').toString(),
            address: (m['deviceName'] ?? '').toString(),
            transport: 'usb',
            hasPermission: m['hasPermission'] == true,
          ),
        )
        .where((d) => d.address.isNotEmpty)
        .toList();
  }

  Future<ThermalPrintResult> printViaBluetooth({
    required String address,
    required Uint8List bytes,
  }) async {
    try {
      final granted = await _ensureBluetoothPermissions();
      if (!granted) {
        return const ThermalPrintResult(
          success: false,
          message: 'Bluetooth permission denied. Allow Nearby Devices in Settings.',
        );
      }
      await _channel.invokeMethod<dynamic>('printBluetoothBytes', {
        'address': address,
        'bytes': bytes,
      });
      return ThermalPrintResult(
        success: true,
        message: 'Printed to Bluetooth printer ($address).',
      );
    } on PlatformException catch (e) {
      return ThermalPrintResult(
        success: false,
        message: e.message ?? 'Bluetooth print failed (${e.code}).',
      );
    } catch (e) {
      return ThermalPrintResult(success: false, message: 'Bluetooth print failed: $e');
    }
  }

  Future<ThermalPrintResult> printViaUsb({
    required Uint8List bytes,
    String? deviceName,
  }) async {
    try {
      await _channel.invokeMethod<dynamic>('printUsbBytes', {
        'deviceName': deviceName,
        'bytes': bytes,
      });
      return const ThermalPrintResult(
        success: true,
        message: 'Printed to USB / OTG thermal printer.',
      );
    } on PlatformException catch (e) {
      return ThermalPrintResult(
        success: false,
        message: e.message ?? 'USB print failed (${e.code}).',
      );
    } catch (e) {
      return ThermalPrintResult(success: false, message: 'USB print failed: $e');
    }
  }

  Future<ThermalPrintResult> printViaLan({
    required String ip,
    required int port,
    required Uint8List bytes,
  }) async {
    Socket? socket;
    try {
      socket = await Socket.connect(
        ip.trim(),
        port,
        timeout: const Duration(seconds: 5),
      );
      socket.add(bytes);
      await socket.flush();
      await socket.close();
      return ThermalPrintResult(
        success: true,
        message: 'Sent print job to LAN printer $ip:$port.',
      );
    } catch (e) {
      return ThermalPrintResult(
        success: false,
        message: 'Could not reach LAN printer $ip:$port ($e).',
      );
    } finally {
      socket?.destroy();
    }
  }

  Future<ThermalPrintResult> printViaSystem({
    required String jobName,
    required String html,
    String format = '80mm',
  }) async {
    try {
      await _channel.invokeMethod<dynamic>('printSystemHtml', {
        'jobName': jobName,
        'html': html,
        'format': format,
      });
      return ThermalPrintResult(
        success: true,
        message: 'Sent $format receipt to system print ($jobName).',
      );
    } on PlatformException catch (e) {
      return ThermalPrintResult(
        success: false,
        message: e.message ?? 'System print failed (${e.code}).',
      );
    } catch (e) {
      return ThermalPrintResult(success: false, message: 'System print failed: $e');
    }
  }

  static Uint8List buildEscPosReceiptBytes({
    required String companyName,
    required String branchName,
    String? gstin,
    required String referenceNo,
    required String tokenNumber,
    required String customerName,
    required String orderType,
    required String paymentMethod,
    required List<({String name, double qty, double unitPrice, String? note})> items,
    double discount = 0,
    double packingCharge = 0,
    double taxAmount = 0,
    double grandTotal = 0,
    bool is58mm = false,
    bool isKot = false,
    bool includeTokenStub = true,
    bool autoCut = true,
    bool kickDrawer = false,
    int copies = 1,
  }) {
    final width = is58mm ? 32 : 42;
    final sep = '-' * width;
    final buf = <int>[];

    void addAscii(String line) {
      buf.addAll(latin1.encode('${line.replaceAll('₹', 'Rs.')}\n'));
    }

    String padPair(String left, String right) {
      final cleanL = left.replaceAll('₹', 'Rs.');
      final cleanR = right.replaceAll('₹', 'Rs.');
      final maxL = (width - cleanR.length - 1).clamp(4, width);
      final trimmedL = cleanL.length > maxL ? cleanL.substring(0, maxL) : cleanL;
      final spaces = (width - trimmedL.length - cleanR.length).clamp(1, width);
      return '$trimmedL${' ' * spaces}$cleanR';
    }

    for (var copy = 0; copy < copies.clamp(1, 5); copy++) {
      // ESC @ Initialize printer
      buf.addAll([0x1B, 0x40]);
      // Center align + bold double height for header
      buf.addAll([0x1B, 0x61, 0x01, 0x1B, 0x45, 0x01]);
      addAscii(isKot ? '*** KITCHEN KOT ***' : companyName.toUpperCase());
      buf.addAll([0x1B, 0x45, 0x00]);
      if (!isKot && branchName.trim().isNotEmpty) {
        addAscii(branchName);
      }
      if (!isKot && gstin != null && gstin.trim().isNotEmpty) {
        addAscii('GSTIN: $gstin');
      }
      addAscii('TOKEN #$tokenNumber | $orderType');
      buf.addAll([0x1B, 0x61, 0x00]);
      addAscii(sep);
      addAscii('Ref: $referenceNo');
      addAscii('Cust: $customerName');
      addAscii(sep);

      for (final item in items) {
        final q = (item.qty - item.qty.roundToDouble()).abs() < 0.001
            ? item.qty.round().toString()
            : item.qty.toStringAsFixed(2);
        if (isKot) {
          addAscii('[ ${q}x ] ${item.name}');
        } else {
          final right = 'Rs.${(item.qty * item.unitPrice).toStringAsFixed(2)}';
          addAscii(padPair('${q}x ${item.name}', right));
        }
        if (item.note != null && item.note!.trim().isNotEmpty) {
          addAscii('  * ${item.note!.trim()}');
        }
      }

      addAscii(sep);
      if (!isKot) {
        if (discount > 0.001) {
          addAscii(padPair('Discount', '-Rs.${discount.toStringAsFixed(2)}'));
        }
        if (packingCharge > 0.001) {
          addAscii(padPair('Packing Charge', 'Rs.${packingCharge.toStringAsFixed(2)}'));
        }
        if (taxAmount > 0.001) {
          addAscii(padPair('Tax / GST', 'Rs.${taxAmount.toStringAsFixed(2)}'));
        }
        buf.addAll([0x1B, 0x45, 0x01]);
        addAscii(padPair('GRAND TOTAL', 'Rs.${grandTotal.toStringAsFixed(2)}'));
        buf.addAll([0x1B, 0x45, 0x00]);
        addAscii('Paid via: $paymentMethod');
        if (includeTokenStub) {
          addAscii(sep);
          buf.addAll([0x1B, 0x61, 0x01]);
          addAscii('TOKEN #$tokenNumber (${items.length} items)');
          buf.addAll([0x1B, 0x61, 0x00]);
        }
      }

      addAscii('');
      addAscii('Thank you!');
      addAscii('');
      addAscii('');
      addAscii('');

      if (!isKot && kickDrawer && copy == 0) {
        // ESC p 0 25 250 — kick cash drawer
        buf.addAll([0x1B, 0x70, 0x00, 0x19, 0xFA]);
      }
      if (autoCut) {
        // GS V 66 0 — partial cut with feed
        buf.addAll([0x1D, 0x56, 0x42, 0x00]);
      }
    }
    return Uint8List.fromList(buf);
  }

  static Uint8List buildTsplLabelBytes(String tsplPayload, {int copies = 1}) {
    final single = tsplPayload.endsWith('\n') ? tsplPayload : '$tsplPayload\n';
    final repeated = List.filled(copies.clamp(1, 5), single).join();
    return Uint8List.fromList(utf8.encode(repeated));
  }

  static String buildReceiptHtml({
    required String companyName,
    required String branchName,
    String? gstin,
    required String referenceNo,
    required String tokenNumber,
    required String customerName,
    required String orderType,
    required String paymentMethod,
    required List<({String name, double qty, double unitPrice, String? note})> items,
    double discount = 0,
    double packingCharge = 0,
    double taxAmount = 0,
    required double grandTotal,
    bool is58mm = false,
    String? format,
  }) {
    final normalized = (format ?? (is58mm ? '58mm' : '80mm')).toLowerCase();
    final widthMm = normalized == 'a4' ? '210mm' : (normalized == '58mm' || is58mm ? '58mm' : '80mm');
    final pageDecl = normalized == 'a4' ? 'A4 portrait' : '$widthMm auto';
    final rows = items.map((i) {
      final q = (i.qty - i.qty.roundToDouble()).abs() < 0.001
          ? i.qty.round().toString()
          : i.qty.toStringAsFixed(2);
      final lineTotal = (i.qty * i.unitPrice).toStringAsFixed(2);
      final escName = const HtmlEscape().convert(i.name);
      final escNote = i.note != null && i.note!.trim().isNotEmpty
          ? '<div style="font-size:10px;">* ${const HtmlEscape().convert(i.note!)}</div>'
          : '';
      return '<tr><td>${q}x $escName$escNote</td><td style="text-align:right;">Rs.$lineTotal</td></tr>';
    }).join();

    final escCompany = const HtmlEscape().convert(companyName);
    final escBranch = const HtmlEscape().convert(branchName);
    final escRef = const HtmlEscape().convert(referenceNo);
    final escCustomer = const HtmlEscape().convert(customerName);

    return '''<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<style>
  @page { size: $pageDecl; margin: 2mm; }
  body { font-family: monospace; font-size: 12px; color: #000; margin: 0; padding: 2mm; }
  .center { text-align: center; }
  .bold { font-weight: bold; }
  hr { border: none; border-top: 1px dashed #000; margin: 5px 0; }
  table { width: 100%; border-collapse: collapse; font-size: 11px; }
  td { padding: 2px 0; vertical-align: top; }
</style>
</head>
<body>
  <div class="center bold" style="font-size:14px;">$escCompany</div>
  <div class="center">$escBranch</div>
  ${gstin != null && gstin.isNotEmpty ? '<div class="center">GSTIN: ${const HtmlEscape().convert(gstin)}</div>' : ''}
  <div class="center bold">TOKEN #$tokenNumber ($orderType)</div>
  <hr>
  <div>Ref: $escRef</div>
  <div>Cust: $escCustomer</div>
  <hr>
  <table>$rows</table>
  <hr>
  ${discount > 0 ? '<div>Discount: -Rs.${discount.toStringAsFixed(2)}</div>' : ''}
  ${packingCharge > 0 ? '<div>Packing: Rs.${packingCharge.toStringAsFixed(2)}</div>' : ''}
  ${taxAmount > 0 ? '<div>Tax: Rs.${taxAmount.toStringAsFixed(2)}</div>' : ''}
  <div class="bold" style="font-size:14px;display:flex;justify-content:space-between;">
    <span>GRAND TOTAL</span><span>Rs.${grandTotal.toStringAsFixed(2)}</span>
  </div>
  <div>Payment: $paymentMethod</div>
</body>
</html>''';
  }
}
