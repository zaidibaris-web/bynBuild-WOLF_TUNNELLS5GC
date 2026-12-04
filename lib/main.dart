import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart' show FilePicker;
import 'package:flutter_v2ray/flutter_v2ray.dart';
import 'package:mobile_scanner/mobile_scanner.dart' show MobileScanner;
import 'package:qr_flutter/qr_flutter.dart' show QrImageView;
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

const ch = MethodChannel('mytunnel/vpn');
void Function(V2RayStatus)? v2Listener;
final FlutterV2ray v2 =
    FlutterV2ray(onStatusChanged: (s) => v2Listener?.call(s));

const telegramUrl = 'https://t.me/ZAIDIOFFCIEL_FREE';
const appName = 'WOLF TUNNEL';

const kBg = Color(0xFF0A0E1A);
const kBg2 = Color(0xFF0D1324);
const kCard = Color(0xFF131A2E);
const kCyan = Color(0xFF00E5FF);
const kViolet = Color(0xFF7C4DFF);
const kGreen = Color(0xFF00F5A0);


Future<void> openLink(String url) async {
  try {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {}
}

List<int> xorCrypt(List<int> data, String hwid, List<int> nonce) {
  final key = sha256.convert(utf8.encode('wolf-tunnel-v2|$hwid|k9#Zp')).bytes;
  final ks = <int>[];
  var i = 0;
  while (ks.length < data.length) {
    ks.addAll(Hmac(sha256, key)
        .convert([...nonce, i & 255, (i >> 8) & 255, (i >> 16) & 255]).bytes);
    i++;
  }
  return List<int>.generate(data.length, (k) => data[k] ^ ks[k]);
}

Map<String, dynamic> buildEnvelope(
    {required List<Server> list,
    required String name,
    required String note,
    required bool lock,
    String hwid = '',
    int expiry = 0,
    bool noWifi = false,
    bool noRoot = false}) {
  final payload = utf8.encode(jsonEncode({
    'servers': list
        .map((e) => {'n': e.name, 'c': e.config, 't': e.type, 'x': e.extra})
        .toList()
  }));
  final rnd = Random.secure();
  final nonce = List<int>.generate(12, (_) => rnd.nextInt(256));
  final data = lock ? xorCrypt(payload, hwid, nonce) : payload;
  return {
    'app': appName,
    'v': 2,
    'name': name,
    'note': note,
    'enc': lock,
    'hwid': hwid,
    'expiry': expiry,
    'noWifi': noWifi,
    'noRoot': noRoot,
    'nonce': base64.encode(nonce),
    'data': base64.encode(data),
  };
}

void main() => runApp(const App());

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: appName,
        theme: ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          colorScheme: ColorScheme.fromSeed(
                  seedColor: kViolet, brightness: Brightness.dark)
              .copyWith(
                  primary: kCyan,
                  secondary: kViolet,
                  surface: kCard,
                  primaryContainer: const Color(0xFF12324A)),
          scaffoldBackgroundColor: kBg,
          appBarTheme: const AppBarTheme(
              backgroundColor: Colors.transparent,
              elevation: 0,
              scrolledUnderElevation: 0,
              centerTitle: true),
          cardTheme: CardTheme(
              color: kCard,
              elevation: 0,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: const BorderSide(color: Colors.white10))),
          drawerTheme: const DrawerThemeData(backgroundColor: kBg2),
          floatingActionButtonTheme: const FloatingActionButtonThemeData(
              backgroundColor: kViolet, foregroundColor: Colors.white),
        ),
        builder: (c, w) =>
            Directionality(textDirection: TextDirection.rtl, child: w!),
        home: const Home(),
      );
}

class Server {
  String name;
  String config;
  String type; // wg | v2
  bool locked;
  String extra;
  Map<String, dynamic> rules;
  Server(this.name, this.config,
      [this.type = 'wg',
      this.locked = false,
      this.extra = '',
      this.rules = const <String, dynamic>{}]);
  bool get hard => rules['hard'] == true;
  Map<String, dynamic> toJson() => {
        'n': name,
        'c': config,
        't': type,
        'l': locked,
        'x': extra,
        'r': rules
      };
  factory Server.fromJson(Map<String, dynamic> j) => Server(
      j['n'] as String,
      j['c'] as String,
      (j['t'] as String?) ?? 'wg',
      (j['l'] as bool?) ?? false,
      (j['x'] as String?) ?? '',
      j['r'] is Map
          ? Map<String, dynamic>.from(j['r'] as Map)
          : <String, dynamic>{});
  bool get isV2 => type == 'v2';
  bool get isOv => type == 'ovpn';
  String get endpoint => locked
      ? 'محمي 🔒'
      : isV2
      ? 'V2Ray • ${config.split('://').first.toUpperCase()}'
      : isOv
      ? 'OpenVPN • ${RegExp(r'^\s*remote\s+(\S+)', multiLine: true).firstMatch(config)?.group(1) ?? ''}'
      : (RegExp(r'Endpoint\s*=\s*(\S+)').firstMatch(config)?.group(1) ?? '');
}

String fmt(int b) {
  const u = ['B', 'KB', 'MB', 'GB', 'TB'];
  double v = b.toDouble();
  int i = 0;
  while (v >= 1024 && i < 4) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(i == 0 ? 0 : 2)} ${u[i]}';
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  List<Server> servers = [];
  int sel = 0;
  bool connected = false, busy = false;
  String? active; // wg | v2
  Completer<bool>? v2c;
  int rx = 0, tx = 0, rxSpeed = 0, txSpeed = 0;
  DateTime? start;
  Timer? timer;
  SharedPreferences? prefs;

  @override
  void initState() {
    super.initState();
    v2Listener = onV2;
    WidgetsBinding.instance.addObserver(this);
    init();
    timer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
  }

  @override
  void dispose() {
    timer?.cancel();
    v2Listener = null;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) checkIncoming();
  }

  Future<void> checkIncoming() async {
    try {
      final t = await ch.invokeMethod<String>('takeImport');
      if (t != null && t.isNotEmpty && mounted) {
        importText(t, fallback: 'Server');
      }
    } catch (_) {}
  }

  Future<void> init() async {
    prefs = await SharedPreferences.getInstance();
    final raw = prefs!.getString('servers');
    if (raw != null) {
      try {
        servers = (jsonDecode(raw) as List)
            .map((e) => Server.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      } catch (_) {}
    }
    sel = prefs!.getInt('sel') ?? 0;
    if (sel >= servers.length) sel = 0;
    try {
      await v2.initializeV2Ray();
    } catch (_) {}
    try {
      connected = await ch.invokeMethod<bool>('status') ?? false;
      if (connected) {
        start = DateTime.now();
        active = 'wg';
      }
    } catch (_) {}
    if (mounted) setState(() {});
    checkIncoming();
  }

  void onV2(V2RayStatus s) {
    if (!mounted) return;
    if (s.state == 'CONNECTED') {
      final c = v2c;
      if (c != null && !c.isCompleted) c.complete(true);
      setState(() {
        if (active == null) {
          active = 'v2';
          connected = true;
          start ??= DateTime.now();
        }
        if (active == 'v2') {
          rx = s.download;
          tx = s.upload;
          rxSpeed = s.downloadSpeed;
          txSpeed = s.uploadSpeed;
        }
      });
    } else if (s.state == 'DISCONNECTED' && active == 'v2') {
      setState(() {
        connected = false;
        active = null;
        start = null;
        rxSpeed = 0;
        txSpeed = 0;
      });
    }
  }

  void save() {
    prefs?.setString(
        'servers', jsonEncode(servers.map((e) => e.toJson()).toList()));
    prefs?.setInt('sel', sel);
  }

  String hashPin(String p) =>
      sha256.convert(utf8.encode('mytunnel:$p')).toString();

  Future<String?> pinDialog(String title) {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          maxLength: 8,
          textAlign: TextAlign.center,
          decoration: const InputDecoration(hintText: '••••'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, c.text),
              child: const Text('تأكيد')),
        ],
      ),
    );
  }

  Future<bool> verifyPin() async {
    final saved = prefs?.getString('pin');
    if (saved == null) return true;
    final p = await pinDialog('أدخل الرمز السري');
    if (p == null) return false;
    if (hashPin(p) == saved) return true;
    msg('الرمز غير صحيح');
    return false;
  }

  Future<bool> createPin() async {
    final a = await pinDialog('أنشئ رمزًا سريًا (4 أرقام على الأقل)');
    if (a == null) return false;
    if (a.length < 4) {
      msg('الرمز قصير جدًا');
      return false;
    }
    final b = await pinDialog('أعد إدخال الرمز');
    if (b == null) return false;
    if (b != a) {
      msg('الرمزان غير متطابقين');
      return false;
    }
    await prefs?.setString('pin', hashPin(a));
    return true;
  }

  Future<bool> gate(int i) async {
    if (servers[i].hard) {
      msg('هذا السيرفر مقفل من صاحبه ولا يمكن تعديله أو مشاركته');
      return false;
    }
    return !servers[i].locked || await verifyPin();
  }

  Future<void> toggleLock(int i) async {
    final s = servers[i];
    if (s.hard) {
      msg('هذا السيرفر مقفل من صاحبه');
      return;
    }
    if (s.locked) {
      if (!await verifyPin()) return;
      setState(() => s.locked = false);
      msg('تم إلغاء حماية السيرفر');
    } else {
      if (prefs?.getString('pin') == null && !await createPin()) return;
      setState(() => s.locked = true);
      msg('تم حماية السيرفر');
    }
    save();
  }

  Future<void> shareApp() async {
    try {
      final src = await ch.invokeMethod<String>('apkPath');
      if (src == null) throw 'no apk';
      final dest = '${Directory.systemTemp.path}/WOLF_TUNNEL.apk';
      await File(src).copy(dest);
      await Share.shareXFiles(
          [XFile(dest, mimeType: 'application/vnd.android.package-archive', name: 'WOLF_TUNNEL.apk')],
          text: 'حمّل تطبيق $appName\n$telegramUrl');
    } catch (_) {
      msg('تعذّرت مشاركة التطبيق');
    }
  }

  Future<void> shareConfig() async {
    var list = servers.where((e) => !e.hard).toList();
    if (list.any((e) => e.locked) && !await verifyPin()) {
      list = list.where((e) => !e.locked).toList();
      msg('السيرفرات المحمية لن تُضمَّن في الملف');
    }
    if (list.isEmpty) {
      msg('لا توجد سيرفرات قابلة للتصدير');
      return;
    }
    if (!mounted) return;
    Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) =>
                ExportPage(list: list, defaultName: 'wolf_tunnel_config')));
  }

  Future<String> deviceId() async {
    try {
      final id = await ch.invokeMethod<String>('hwid') ?? '';
      return sha256.convert(utf8.encode('wolf:$id')).toString().substring(0, 16);
    } catch (_) {
      return '';
    }
  }

  Future<void> showHwid() async {
    final id = await deviceId();
    await Clipboard.setData(ClipboardData(text: id));
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('معرّف جهازك (HWID)'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          SelectableText(id,
              textDirection: TextDirection.ltr,
              style: const TextStyle(
                  fontSize: 22, letterSpacing: 2, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          const Text('تم نسخه تلقائيًا. أرسله لمن سيصدّر لك ملفًا مرتبطًا بجهازك.',
              style: TextStyle(fontSize: 13)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('حسنًا'))
        ],
      ),
    );
  }

  Future<String?> checkRules(Server s) async {
    final r = s.rules;
    if (r.isEmpty) return null;
    final exp = (r['expiry'] as num?)?.toInt() ?? 0;
    if (exp > 0 && DateTime.now().millisecondsSinceEpoch > exp) {
      return 'انتهت صلاحية هذا السيرفر';
    }
    final hw = (r['hwid'] as String?) ?? '';
    if (hw.isNotEmpty && hw != await deviceId()) {
      return 'هذا السيرفر مخصص لجهاز آخر';
    }
    try {
      if (r['noWifi'] == true && await ch.invokeMethod<bool>('isWifi') == true) {
        return 'هذا السيرفر لا يعمل عبر WiFi، استخدم بيانات الهاتف';
      }
      if (r['noRoot'] == true &&
          await ch.invokeMethod<bool>('isRooted') == true) {
        return 'هذا السيرفر لا يعمل على أجهزة الروت';
      }
    } catch (_) {}
    return null;
  }

  Future<List<Server>> readEnvelope(Map j) async {
    final exp = (j['expiry'] as num?)?.toInt() ?? 0;
    if (exp > 0 && DateTime.now().millisecondsSinceEpoch > exp) {
      throw 'انتهت صلاحية هذا الملف';
    }
    final hw = ((j['hwid'] as String?) ?? '').toLowerCase();
    if (hw.isNotEmpty && hw != await deviceId()) {
      throw 'هذا الملف مخصص لجهاز آخر';
    }
    if (j['noRoot'] == true && await ch.invokeMethod<bool>('isRooted') == true) {
      throw 'هذا الملف لا يعمل على أجهزة الروت';
    }
    final enc = j['enc'] == true;
    final raw = base64.decode(j['data'] as String);
    final nonce = base64.decode(j['nonce'] as String);
    final bytes = enc ? xorCrypt(raw, hw, nonce) : raw;
    final m = jsonDecode(utf8.decode(bytes)) as Map;
    final rules = <String, dynamic>{
      'hard': enc,
      'hwid': hw,
      'noWifi': j['noWifi'] == true,
      'noRoot': j['noRoot'] == true,
      'expiry': exp,
      'note': (j['note'] ?? '').toString(),
    };
    return (m['servers'] as List).map((e) {
      final sv = Server.fromJson(Map<String, dynamic>.from(e as Map));
      sv.rules = rules;
      sv.locked = enc;
      return sv;
    }).toList();
  }

  Future<int> importText(String text, {String fallback = 'Server'}) async {
    final t = text.trim();
    final found = <Server>[];
    try {
      final j = jsonDecode(t);
      if (j is Map && j['v'] == 2 && j['data'] is String) {
        try {
          found.addAll(await readEnvelope(j));
        } on String catch (e) {
          msg(e);
          return 0;
        } catch (_) {
          msg('تعذّر فتح الملف (تالف أو مرتبط بجهاز آخر)');
          return 0;
        }
      } else if (j is Map && j['servers'] is List) {
        for (final e in j['servers'] as List) {
          found.add(
              Server.fromJson(Map<String, dynamic>.from(e as Map))..locked = false);
        }
      }
    } catch (_) {}
    if (found.isEmpty && t.contains('[Interface]') && t.contains('[Peer]')) {
      found.add(Server(fallback, t, 'wg'));
    }
    if (found.isEmpty) {
      for (final line in t.split(RegExp(r'\s+'))) {
        if (!RegExp(r'^(vmess|vless|trojan)://', caseSensitive: false)
            .hasMatch(line)) {
          continue;
        }
        try {
          final p = FlutterV2ray.parseFromURL(line);
          found.add(Server(p.remark.isEmpty ? fallback : p.remark, line, 'v2'));
        } catch (_) {}
      }
    }
    var added = 0;
    setState(() {
      for (final n in found) {
        if (!servers.any((e) => e.config == n.config)) {
          servers.add(n);
          added++;
        }
      }
    });
    if (added > 0) save();
    msg(found.isEmpty
        ? 'لم أجد سيرفرًا صالحًا في المحتوى'
        : added == 0
            ? 'لا توجد سيرفرات جديدة'
            : 'تمت إضافة $added سيرفر');
    final notes = found
        .map((e) => (e.rules['note'] ?? '').toString())
        .where((e) => e.isNotEmpty)
        .toSet();
    if (added > 0 && notes.isNotEmpty && mounted) {
      showDialog(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('ملاحظة من المُرسل'),
          content: Text(notes.join('\n')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('حسنًا'))
          ],
        ),
      );
    }
    return added;
  }

  Future<void> importConfig() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    importText(d?.text ?? '');
  }

  Future<void> importFile() async {
    try {
      final r = await FilePicker.platform.pickFiles(withData: true);
      if (r == null) return;
      final f = r.files.single;
      final bytes = f.bytes ?? await File(f.path!).readAsBytes();
      importText(utf8.decode(bytes, allowMalformed: true),
          fallback: f.name.replaceAll(RegExp(r'\.[^.]*$'), ''));
    } catch (_) {
      msg('تعذّرت قراءة الملف');
    }
  }

  Future<void> addScan() async {
    final r = await Navigator.push<String>(
        context, MaterialPageRoute(builder: (_) => const ScanPage()));
    if (r != null && mounted) importText(r);
  }

  Future<void> serverMenu(int i) async {
    final s = servers[i];
    final act = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              leading: const Icon(Icons.link),
              title: const Text('مشاركة كرابط / نص'),
              onTap: () => Navigator.pop(c, 'text')),
          ListTile(
              leading: const Icon(Icons.insert_drive_file_outlined),
              title: const Text('تصدير كملف (خيارات)'),
              onTap: () => Navigator.pop(c, 'file')),
          ListTile(
              leading: const Icon(Icons.qr_code_2),
              title: const Text('QR code'),
              onTap: () => Navigator.pop(c, 'qr')),
          ListTile(
              leading: Icon(s.locked ? Icons.lock_open : Icons.lock),
              title: Text(s.locked ? 'إلغاء الحماية' : 'حماية السيرفر'),
              onTap: () => Navigator.pop(c, 'lock')),
        ]),
      ),
    );
    if (act == null) return;
    if (act == 'lock') {
      toggleLock(i);
      return;
    }
    if (!await gate(i)) return;
    try {
      if (act == 'text') {
        await Share.share(s.config, subject: s.name);
      } else if (act == 'file') {
        if (!mounted) return;
        await Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => ExportPage(list: [s], defaultName: s.name)));
      } else if (act == 'qr') {
        if (!mounted) return;
        await showDialog(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(s.name, maxLines: 2, overflow: TextOverflow.ellipsis),
            content: SizedBox(
              width: 260,
              height: 260,
              child: QrImageView(
                data: s.config,
                backgroundColor: Colors.white,
                padding: const EdgeInsets.all(10),
                errorStateBuilder: (_, __) =>
                    const Center(child: Text('الإعداد طويل جدًا لعرضه كـ QR')),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(c), child: const Text('إغلاق'))
            ],
          ),
        );
      }
    } catch (_) {
      msg('تعذّرت المشاركة');
    }
  }

  void msg(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> tick() async {
    if (!connected || busy || active != 'wg') return;
    try {
      final m = Map<String, dynamic>.from(await ch.invokeMethod('stats') as Map);
      final nrx = (m['rx'] as num).toInt();
      final ntx = (m['tx'] as num).toInt();
      if (!mounted) return;
      setState(() {
        if (m['up'] != true) {
          connected = false;
          start = null;
          rxSpeed = 0;
          txSpeed = 0;
        } else {
          rxSpeed = nrx >= rx ? nrx - rx : 0;
          txSpeed = ntx >= tx ? ntx - tx : 0;
          rx = nrx;
          tx = ntx;
        }
      });
    } catch (_) {}
  }

  Future<bool> hasInternet() async {
    try {
      final r = await InternetAddress.lookup('google.com')
          .timeout(const Duration(seconds: 5));
      return r.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> toggle() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (connected) {
        if (active == 'v2') {
          v2.stopV2Ray();
        } else {
          await ch.invokeMethod('disconnect');
        }
        connected = false;
        active = null;
        start = null;
        rxSpeed = 0;
        txSpeed = 0;
      } else {
        if (servers.isEmpty) {
          msg('أضف سيرفر أولاً');
          return;
        }
        if (!await hasInternet()) {
          msg('لا يوجد اتصال بالإنترنت');
          return;
        }
        final s = servers[sel];
        final why = await checkRules(s);
        if (why != null) {
          msg(why);
          return;
        }
        if (s.isV2) {
          final p = FlutterV2ray.parseFromURL(s.config);
          if (!await v2.requestPermission()) {
            msg('تم رفض إذن VPN');
            return;
          }
          v2c = Completer<bool>();
          v2.startV2Ray(
            remark: p.remark,
            config: p.getFullConfiguration(),
            blockedApps: null,
            bypassSubnets: null,
            proxyOnly: false,
          );
          final ok = await v2c!.future
              .timeout(const Duration(seconds: 20), onTimeout: () => false);
          if (!ok) {
            v2.stopV2Ray();
            msg('فشل الاتصال بالسيرفر');
            return;
          }
          active = 'v2';
        } else {
          await ch.invokeMethod('connect', s.config);
          active = 'wg';
        }
        connected = true;
        start = DateTime.now();
        rx = 0;
        tx = 0;
      }
    } on PlatformException catch (e) {
      msg(e.message ?? 'حدث خطأ');
    } catch (e) {
      msg('حدث خطأ: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> add() async {
    final t = await showModalBottomSheet<String>(
        context: context,
        builder: (c) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                  leading: const Icon(Icons.vpn_key),
                  title: const Text('WireGuard'),
                  onTap: () => Navigator.pop(c, 'wg')),
              ListTile(
                  leading: const Icon(Icons.cloud),
                  title: const Text('Cloudflare WebSocket (VLESS / VMess / Trojan)'),
                  onTap: () => Navigator.pop(c, 'cf')),
              ListTile(
                  leading: const Icon(Icons.link),
                  title: const Text('V2Ray من رابط (vmess / vless / trojan)'),
                  onTap: () => Navigator.pop(c, 'v2')),
              ListTile(
                  leading: const Icon(Icons.insert_drive_file_outlined),
                  title: const Text('من ملف'),
                  onTap: () => Navigator.pop(c, 'file')),
              ListTile(
                  leading: const Icon(Icons.qr_code_scanner),
                  title: const Text('QR code / رابط'),
                  onTap: () => Navigator.pop(c, 'qr')),
            ])));
    if (t == 'wg') edit();
    if (t == 'v2') editV2();
    if (t == 'cf') addCf();
    if (t == 'file') importFile();
    if (t == 'qr') addScan();
  }

  Future<void> addCf() async {
    final r = await Navigator.push<Server>(
        context, MaterialPageRoute(builder: (_) => const CfPage()));
    if (r == null) return;
    setState(() {
      servers.add(r);
      if (!connected) sel = servers.length - 1;
    });
    save();
  }

  Future<void> editV2([int? i]) async {
    if (connected && i != null && i == sel) {
      msg('افصل الاتصال أولاً');
      return;
    }
    final r = await Navigator.push<List<Server>>(
        context,
        MaterialPageRoute(
            builder: (_) => V2Page(server: i == null ? null : servers[i])));
    if (r == null || r.isEmpty) return;
    setState(() {
      if (i == null) {
        servers.addAll(r);
        if (!connected) sel = servers.length - 1;
      } else {
        r.first.locked = servers[i].locked;
        r.first.rules = servers[i].rules;
        servers[i] = r.first;
      }
    });
    save();
  }

  Future<void> edit([int? i]) async {
    if (connected && i != null && i == sel) {
      msg('افصل الاتصال أولاً');
      return;
    }
    if (i != null && !await gate(i)) return;
    if (i != null && servers[i].isV2) {
      editV2(i);
      return;
    }
    final r = await Navigator.push<Server>(
        context,
        MaterialPageRoute(
            builder: (_) => EditPage(server: i == null ? null : servers[i])));
    if (r == null) return;
    setState(() {
      if (i == null) {
        servers.add(r);
        if (!connected) sel = servers.length - 1;
      } else {
        r.locked = servers[i].locked;
        r.rules = servers[i].rules;
        servers[i] = r;
      }
    });
    save();
  }

  Future<void> remove(int i) async {
    if (connected && i == sel) {
      msg('افصل الاتصال أولاً');
      return;
    }
    if (!servers[i].hard && !await gate(i)) return;
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              title: const Text('حذف السيرفر'),
              content: Text('هل تريد حذف "${servers[i].name}"؟'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('إلغاء')),
                FilledButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('حذف')),
              ],
            ));
    if (ok != true) return;
    setState(() {
      servers.removeAt(i);
      if (i < sel) sel--;
      if (sel >= servers.length) sel = servers.isEmpty ? 0 : servers.length - 1;
    });
    save();
  }

  String dur() {
    if (start == null) return '00:00:00';
    final d = DateTime.now().difference(start!);
    String t(int n) => n.toString().padLeft(2, '0');
    return '${t(d.inHours)}:${t(d.inMinutes % 60)}:${t(d.inSeconds % 60)}';
  }

  Widget statCard(IconData icon, String title, int total, int speed, Color c) => Expanded(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(children: [
              Icon(icon, color: c),
              const SizedBox(height: 6),
              Text(title),
              const SizedBox(height: 4),
              Text(fmt(total),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold)),
              Text('${fmt(speed)}/s',
                  style: const TextStyle(fontSize: 12, color: Colors.grey)),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = connected ? kGreen : Colors.white54;
    return Scaffold(
      appBar: AppBar(
        title: ShaderMask(
          shaderCallback: (r) =>
              const LinearGradient(colors: [kCyan, kViolet]).createShader(r),
          child: const Text(appName,
              style: TextStyle(
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2.5,
                  color: Colors.white)),
        ),
        actions: [
          IconButton(
            tooltip: 'مشاركة التطبيق مع الأصدقاء',
            icon: const Icon(Icons.share_rounded, color: kCyan),
            onPressed: shareApp,
          ),
        ],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: Column(children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 28),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                    colors: [Color(0xFF0F2A4A), Color(0xFF2B1B5E)],
                    begin: Alignment.topRight,
                    end: Alignment.bottomLeft),
              ),
              child: Column(children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white10,
                    border: Border.all(color: kCyan.withOpacity(0.6), width: 2),
                    boxShadow: [
                      BoxShadow(
                          color: kCyan.withOpacity(0.35), blurRadius: 24)
                    ],
                  ),
                  child: const Icon(Icons.vpn_lock, size: 44, color: kCyan),
                ),
                const SizedBox(height: 14),
                ShaderMask(
                  shaderCallback: (r) => const LinearGradient(
                      colors: [kCyan, Colors.white, kViolet]).createShader(r),
                  child: const Text(appName,
                      style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 3,
                          color: Colors.white)),
                ),
              ]),
            ),
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Material(
                color: Colors.transparent,
                child: Ink(
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                        colors: [Color(0xFF2AABEE), Color(0xFF1B6FD1)]),
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                          color: const Color(0xFF2AABEE).withOpacity(0.35),
                          blurRadius: 18,
                          offset: const Offset(0, 6))
                    ],
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () {
                      Navigator.pop(context);
                      openLink(telegramUrl);
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(children: [
                        const CircleAvatar(
                            radius: 24,
                            backgroundColor: Colors.white24,
                            child: Icon(Icons.send_rounded,
                                color: Colors.white, size: 24)),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('انضم إلى قناتنا',
                                    style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.white)),
                                SizedBox(height: 2),
                                Text('@ZAIDIOFFCIEL_FREE',
                                    textDirection: TextDirection.ltr,
                                    style: TextStyle(
                                        fontSize: 13, color: Colors.white70)),
                              ]),
                        ),
                        const Icon(Icons.open_in_new,
                            color: Colors.white70, size: 20),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            ListTile(
              leading: const Icon(Icons.share_rounded, color: kViolet),
              title: const Text('مشاركة التطبيق'),
              subtitle: const Text('أرسل ملف التطبيق لأصدقائك'),
              onTap: () {
                Navigator.pop(context);
                shareApp();
              },
            ),
            ListTile(
              leading: const Icon(Icons.fingerprint, color: kViolet),
              title: const Text('معرّف جهازي (HWID)'),
              subtitle: const Text('لربط ملف تكوين بجهازك'),
              onTap: () {
                Navigator.pop(context);
                showHwid();
              },
            ),
            ListTile(
              leading: const Icon(Icons.upload_file_rounded, color: kCyan),
              title: const Text('مشاركة ملف التكوين'),
              subtitle: const Text('تصدير السيرفرات كملف'),
              onTap: () {
                Navigator.pop(context);
                shareConfig();
              },
            ),
            ListTile(
              leading: const Icon(Icons.download_rounded, color: kGreen),
              title: const Text('استيراد ملف التكوين'),
              subtitle: const Text('انسخ محتوى الملف ثم اضغط هنا'),
              onTap: () {
                Navigator.pop(context);
                importConfig();
              },
            ),
          ]),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
          onPressed: add,
          icon: const Icon(Icons.add),
          label: const Text('إضافة سيرفر')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
        children: [
          const SizedBox(height: 12),
          Center(
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: toggle,
              child: Container(
                width: 170,
                height: 170,
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                      colors: connected
                          ? [kGreen, kCyan]
                          : [kViolet, const Color(0xFF2A3350)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight),
                  boxShadow: [
                    BoxShadow(
                        color: (connected ? kGreen : kViolet)
                            .withOpacity(connected ? 0.5 : 0.25),
                        blurRadius: 40,
                        spreadRadius: 4)
                  ],
                ),
                child: Container(
                  decoration:
                      const BoxDecoration(shape: BoxShape.circle, color: kBg2),
                  child: busy
                      ? const Center(child: CircularProgressIndicator())
                      : Icon(Icons.power_settings_new, size: 80, color: color),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Center(
              child: Text(connected ? 'متصل' : 'غير متصل',
                  style: TextStyle(
                      fontSize: 22, fontWeight: FontWeight.bold, color: color))),
          Center(
              child: Text(
                  connected
                      ? dur()
                      : (servers.isEmpty
                          ? 'لا يوجد سيرفرات'
                          : servers[sel].name),
                  style: const TextStyle(fontSize: 16, color: Colors.grey))),
          const SizedBox(height: 16),
          Row(children: [
            statCard(Icons.arrow_downward, 'تحميل', rx, rxSpeed, kGreen),
            statCard(Icons.arrow_upward, 'رفع', tx, txSpeed, kViolet),
          ]),
          const SizedBox(height: 12),
          const Text('السيرفرات',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          if (servers.isEmpty)
            const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('اضغط "إضافة سيرفر" لإضافة سيرفرك')))
          else
            for (int i = 0; i < servers.length; i++)
              Card(
                color: i == sel ? cs.primaryContainer.withOpacity(0.35) : null,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: BorderSide(
                        color: i == sel
                            ? kCyan.withOpacity(0.7)
                            : Colors.white10)),
                child: ListTile(
                  leading: Icon(
                      i == sel ? Icons.check_circle : Icons.circle_outlined,
                      color: i == sel ? cs.primary : null),
                  title: Text(servers[i].name),
                  subtitle: Text(servers[i].endpoint,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.right),
                  onTap: () {
                    if (connected) {
                      msg('افصل الاتصال أولاً');
                      return;
                    }
                    setState(() => sel = i);
                    save();
                  },
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.edit),
                        onPressed: () => edit(i)),
                    IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.delete),
                        onPressed: () => remove(i)),
                    IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'مشاركة',
                        icon: Icon(
                            servers[i].locked ? Icons.lock : Icons.share,
                            color: servers[i].locked ? kGreen : null),
                        onPressed: () => serverMenu(i)),
                  ]),
                ),
              ),
        ],
      ),
    );
  }
}

class EditPage extends StatefulWidget {
  final Server? server;
  const EditPage({super.key, this.server});
  @override
  State<EditPage> createState() => _EditPageState();
}

class _EditPageState extends State<EditPage> {
  final formKey = GlobalKey<FormState>();
  final name = TextEditingController();
  final f = <String, TextEditingController>{
    'privatekey': TextEditingController(),
    'address': TextEditingController(),
    'dns': TextEditingController(text: '1.1.1.1'),
    'publickey': TextEditingController(),
    'presharedkey': TextEditingController(),
    'endpoint': TextEditingController(),
    'allowedips': TextEditingController(text: '0.0.0.0/0, ::/0'),
  };
  static final keyRe = RegExp(r'^[A-Za-z0-9+/]{43}=$');

  @override
  void initState() {
    super.initState();
    final s = widget.server;
    if (s != null) {
      name.text = s.name;
      parse(s.config);
    }
  }

  void parse(String t) {
    for (final raw in t.split('\n')) {
      final l = raw.trim();
      if (l.isEmpty || l.startsWith('#') || l.startsWith('[')) continue;
      final i = l.indexOf('=');
      if (i < 0) continue;
      final k = l.substring(0, i).trim().toLowerCase();
      final v = l.substring(i + 1).trim();
      if (f.containsKey(k)) f[k]!.text = v;
    }
  }

  Future<void> paste() async {
    final d = await Clipboard.getData('text/plain');
    final t = d?.text;
    if (!mounted) return;
    if (t == null || !t.contains('[Interface]')) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('الحافظة لا تحتوي إعداد WireGuard')));
      return;
    }
    setState(() => parse(t));
  }

  void save() {
    if (!formKey.currentState!.validate()) return;
    String g(String k) => f[k]!.text.trim();
    final b = StringBuffer()
      ..writeln('[Interface]')
      ..writeln('PrivateKey = ${g('privatekey')}')
      ..writeln('Address = ${g('address')}');
    if (g('dns').isNotEmpty) b.writeln('DNS = ${g('dns')}');
    b
      ..writeln()
      ..writeln('[Peer]')
      ..writeln('PublicKey = ${g('publickey')}');
    if (g('presharedkey').isNotEmpty) {
      b.writeln('PresharedKey = ${g('presharedkey')}');
    }
    b
      ..writeln('Endpoint = ${g('endpoint')}')
      ..writeln('AllowedIPs = ${g('allowedips')}')
      ..writeln('PersistentKeepalive = 25');
    Navigator.pop(context, Server(name.text.trim(), b.toString()));
  }

  Widget field(String k, String label,
      {bool req = true, bool key = false, String? hint}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: f[k],
        textDirection: TextDirection.ltr,
        decoration: InputDecoration(
            labelText: label, hintText: hint, border: const OutlineInputBorder()),
        validator: (v) {
          final t = (v ?? '').trim();
          if (t.isEmpty) return req ? 'مطلوب' : null;
          if (key && !keyRe.hasMatch(t)) return 'مفتاح غير صالح';
          if (k == 'endpoint' && !t.contains(':')) return 'الصيغة host:port';
          return null;
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.server == null ? 'إضافة سيرفر' : 'تعديل السيرفر')),
      body: Form(
        key: formKey,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          OutlinedButton.icon(
              onPressed: paste,
              icon: const Icon(Icons.paste),
              label: const Text('لصق إعداد كامل من الحافظة')),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextFormField(
              controller: name,
              decoration: const InputDecoration(
                  labelText: 'اسم السيرفر', border: OutlineInputBorder()),
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'مطلوب' : null,
            ),
          ),
          field('endpoint', 'عنوان السيرفر (Endpoint)', hint: '1.2.3.4:51820'),
          field('publickey', 'المفتاح العام للسيرفر (PublicKey)', key: true),
          field('privatekey', 'مفتاحك الخاص (PrivateKey)', key: true),
          field('address', 'عنوانك داخل الشبكة (Address)', hint: '10.0.0.2/32'),
          field('dns', 'DNS', req: false),
          field('presharedkey', 'PresharedKey (اختياري)', req: false, key: true),
          field('allowedips', 'AllowedIPs'),
          const SizedBox(height: 4),
          FilledButton.icon(
              onPressed: save,
              icon: const Icon(Icons.save),
              label: const Text('حفظ')),
        ]),
      ),
    );
  }
}

class V2Page extends StatefulWidget {
  final Server? server;
  const V2Page({super.key, this.server});
  @override
  State<V2Page> createState() => _V2PageState();
}

class _V2PageState extends State<V2Page> {
  final name = TextEditingController();
  final links = TextEditingController();
  String? err;
  int? delay;
  bool testing = false;
  static const schemes = ['vmess://', 'vless://', 'trojan://'];

  @override
  void initState() {
    super.initState();
    final s = widget.server;
    if (s != null) {
      name.text = s.name;
      links.text = s.config;
    }
  }

  List<String> get lines => links.text
      .split(RegExp(r'[\r\n]+'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  Future<void> paste() async {
    final d = await Clipboard.getData('text/plain');
    final t = d?.text;
    if (t == null || t.trim().isEmpty) {
      setState(() => err = 'الحافظة فارغة');
      return;
    }
    setState(() {
      links.text = t.trim();
      err = null;
    });
  }

  Future<void> test() async {
    final ls = lines;
    if (ls.isEmpty) {
      setState(() => err = 'الصق رابط السيرفر');
      return;
    }
    setState(() {
      testing = true;
      delay = null;
      err = null;
    });
    try {
      final p = FlutterV2ray.parseFromURL(ls.first);
      final int d = await v2.getServerDelay(config: p.getFullConfiguration());
      if (mounted) setState(() => delay = d);
    } catch (_) {
      if (mounted) setState(() => delay = -1);
    } finally {
      if (mounted) setState(() => testing = false);
    }
  }

  void save() {
    final ls = lines;
    if (ls.isEmpty) {
      setState(() => err = 'الصق رابط السيرفر');
      return;
    }
    final out = <Server>[];
    for (final l in ls) {
      if (!schemes.any((s) => l.toLowerCase().startsWith(s))) {
        setState(() => err = 'الرابط يجب أن يبدأ بـ vmess:// أو vless:// أو trojan://');
        return;
      }
      try {
        final p = FlutterV2ray.parseFromURL(l);
        p.getFullConfiguration();
        var n = (ls.length == 1 && name.text.trim().isNotEmpty)
            ? name.text.trim()
            : p.remark.trim();
        if (n.isEmpty) n = 'V2Ray';
        out.add(Server(n, l, 'v2'));
      } catch (_) {
        setState(() => err = 'رابط غير صالح');
        return;
      }
    }
    Navigator.pop(context, out);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.server == null ? 'إضافة V2Ray' : 'تعديل V2Ray')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        OutlinedButton.icon(
            onPressed: paste,
            icon: const Icon(Icons.paste),
            label: const Text('لصق الرابط من الحافظة')),
        const SizedBox(height: 14),
        TextField(
          controller: name,
          decoration: const InputDecoration(
              labelText: 'اسم السيرفر (اختياري)',
              border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: links,
          minLines: 4,
          maxLines: 8,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(
              labelText: 'رابط vmess:// أو vless:// أو trojan://',
              helperText: widget.server == null
                  ? 'يمكنك لصق عدة روابط، كل رابط في سطر'
                  : null,
              errorText: err,
              border: const OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        Row(children: [
          OutlinedButton.icon(
              onPressed: testing ? null : test,
              icon: testing
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.speed),
              label: const Text('اختبار التأخير')),
          const SizedBox(width: 12),
          if (delay != null)
            Text(delay! < 0 ? 'فشل' : '$delay ms',
                style: TextStyle(
                    color: delay! < 0 ? Colors.redAccent : Colors.greenAccent)),
        ]),
        const SizedBox(height: 16),
        FilledButton.icon(
            onPressed: save,
            icon: const Icon(Icons.save),
            label: const Text('حفظ')),
      ]),
    );
  }
}

class CfPage extends StatefulWidget {
  const CfPage({super.key});
  @override
  State<CfPage> createState() => _CfPageState();
}

class _CfPageState extends State<CfPage> {
  final formKey = GlobalKey<FormState>();
  String proto = 'vless';
  String net = 'ws';
  bool tls = true;
  final name = TextEditingController();
  final addr = TextEditingController();
  final port = TextEditingController(text: '443');
  final id = TextEditingController();
  final path = TextEditingController(text: '/');
  final host = TextEditingController();
  final sni = TextEditingController();
  String? err;
  static final uuidRe = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');

  String buildLink() {
    final n = name.text.trim();
    final a = addr.text.trim();
    final p = port.text.trim();
    final i = id.text.trim();
    var pa = path.text.trim();
    if (pa.isEmpty) pa = '/';
    final h = (net != 'ws' || host.text.trim().isEmpty) ? a : host.text.trim();
    final s = sni.text.trim().isEmpty ? h : sni.text.trim();
    final sec = tls ? 'tls' : 'none';
    final tail = tls ? '&sni=${Uri.encodeComponent(s)}&fp=chrome' : '';
    final svc = pa.startsWith('/') ? pa.substring(1) : pa;
    final String q;
    if (net == 'grpc') {
      q = 'type=grpc&security=$sec&serviceName=${Uri.encodeComponent(svc)}&mode=gun$tail';
    } else if (net == 'tcp') {
      q = 'type=tcp&security=$sec&headerType=none$tail';
    } else {
      q = 'type=ws&security=$sec&path=${Uri.encodeComponent(pa)}&host=${Uri.encodeComponent(h)}$tail';
    }
    final tag = Uri.encodeComponent(n);
    if (proto == 'vless') return 'vless://$i@$a:$p?encryption=none&$q#$tag';
    if (proto == 'trojan') {
      return 'trojan://${Uri.encodeComponent(i)}@$a:$p?$q#$tag';
    }
    final j = {
      'v': '2',
      'ps': n,
      'add': a,
      'port': p,
      'id': i,
      'aid': '0',
      'scy': 'auto',
      'net': net,
      'type': net == 'grpc' ? 'gun' : 'none',
      'host': net == 'ws' ? h : '',
      'path': net == 'grpc' ? svc : (net == 'ws' ? pa : ''),
      'tls': tls ? 'tls' : '',
      'sni': tls ? s : '',
      'fp': tls ? 'chrome' : '',
    };
    return 'vmess://${base64.encode(utf8.encode(jsonEncode(j)))}';
  }

  void save() {
    if (!formKey.currentState!.validate()) return;
    final link = buildLink();
    try {
      FlutterV2ray.parseFromURL(link).getFullConfiguration();
    } catch (_) {
      setState(() => err = 'البيانات غير صالحة، راجع الحقول');
      return;
    }
    Navigator.pop(context, Server(name.text.trim(), link, 'v2'));
  }

  Widget tf(TextEditingController c, String label,
      {String? hint,
      bool req = true,
      TextInputType? type,
      String? Function(String)? extra}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: c,
        keyboardType: type,
        textDirection: TextDirection.ltr,
        decoration: InputDecoration(
            labelText: label, hintText: hint, border: const OutlineInputBorder()),
        validator: (v) {
          final t = (v ?? '').trim();
          if (t.isEmpty) return req ? 'مطلوب' : null;
          return extra?.call(t);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('V2Ray عبر Cloudflare')),
      body: Form(
        key: formKey,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'vless', label: Text('VLESS')),
              ButtonSegment(value: 'vmess', label: Text('VMess')),
              ButtonSegment(value: 'trojan', label: Text('Trojan')),
            ],
            selected: {proto},
            onSelectionChanged: (s) => setState(() => proto = s.first),
          ),
          const SizedBox(height: 10),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'ws', label: Text('WebSocket')),
              ButtonSegment(value: 'grpc', label: Text('gRPC')),
              ButtonSegment(value: 'tcp', label: Text('TCP')),
            ],
            selected: {net},
            onSelectionChanged: (s) => setState(() => net = s.first),
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextFormField(
              controller: name,
              decoration: const InputDecoration(
                  labelText: 'اسم السيرفر', border: OutlineInputBorder()),
              validator: (v) => (v ?? '').trim().isEmpty ? 'مطلوب' : null,
            ),
          ),
          tf(addr, 'العنوان (دومين Cloudflare أو IP)', hint: 'example.com'),
          tf(port, 'المنفذ (Port)', type: TextInputType.number, extra: (t) {
            final n = int.tryParse(t);
            return (n == null || n < 1 || n > 65535) ? 'منفذ غير صالح' : null;
          }),
          tf(id, proto == 'trojan' ? 'كلمة السر (Password)' : 'UUID',
              extra: (t) => proto != 'trojan' && !uuidRe.hasMatch(t)
                  ? 'UUID غير صالح'
                  : null),
          if (net == 'ws') tf(path, 'مسار WebSocket (Path)', hint: '/', req: false),
          if (net == 'grpc') tf(path, 'اسم الخدمة (serviceName)', req: false),
          if (net == 'ws') tf(host, 'Host (اتركه فارغًا ليأخذ العنوان)', req: false),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('TLS'),
              subtitle: const Text('فعّله مع المنافذ 443 / 2053 / 2083 / 2087 / 2096 / 8443'),
              value: tls,
              onChanged: (v) => setState(() => tls = v)),
          if (tls) tf(sni, 'SNI (اتركه فارغًا ليأخذ Host)', req: false),
          if (err != null)
            Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(err!, style: const TextStyle(color: Colors.redAccent))),
          FilledButton.icon(
              onPressed: save,
              icon: const Icon(Icons.save),
              label: const Text('حفظ')),
        ]),
      ),
    );
  }
}


class ScanPage extends StatefulWidget {
  const ScanPage({super.key});
  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  bool done = false;

  Future<void> paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final t = d?.text ?? '';
    if (t.trim().isNotEmpty && mounted) Navigator.pop(context, t);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('QR code / رابط')),
      body: Stack(children: [
        MobileScanner(
          onDetect: (cap) {
            if (done || cap.barcodes.isEmpty) return;
            final v = cap.barcodes.first.rawValue;
            if (v != null && v.isNotEmpty) {
              done = true;
              Navigator.pop(context, v);
            }
          },
        ),
        Center(
          child: IgnorePointer(
            child: Container(
              width: 250,
              height: 250,
              decoration: BoxDecoration(
                  border: Border.all(color: kCyan, width: 3),
                  borderRadius: BorderRadius.circular(24)),
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 24,
          child: FilledButton.icon(
              onPressed: paste,
              icon: const Icon(Icons.link),
              label: const Text('لصق رابط من الحافظة')),
        ),
      ]),
    );
  }
}

class ExportPage extends StatefulWidget {
  final List<Server> list;
  final String defaultName;
  const ExportPage({super.key, required this.list, required this.defaultName});
  @override
  State<ExportPage> createState() => _ExportPageState();
}

class _ExportPageState extends State<ExportPage> {
  final fileName = TextEditingController();
  final hwid = TextEditingController();
  final note = TextEditingController();
  bool lock = false,
      useHwid = false,
      noWifi = false,
      noRoot = false,
      useExpiry = false,
      saveUnlocked = false;
  DateTime expiry = DateTime.now().add(const Duration(days: 30));

  @override
  void initState() {
    super.initState();
    fileName.text = widget.defaultName;
  }

  void snack(String t) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(t)));

  Future<void> pickDate() async {
    final d = await showDatePicker(
        context: context,
        initialDate: expiry,
        firstDate: DateTime.now(),
        lastDate: DateTime.now().add(const Duration(days: 3650)));
    if (d != null) setState(() => expiry = d);
  }

  Widget cb(String label, bool v, void Function(bool)? on) => Expanded(
        child: CheckboxListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(label, style: const TextStyle(fontSize: 14)),
          value: v,
          onChanged: on == null ? null : (x) => on(x ?? false),
        ),
      );

  Future<void> save() async {
    final name = fileName.text.trim();
    if (name.isEmpty) {
      snack('اكتب اسم الملف');
      return;
    }
    final hw = hwid.text.trim().toLowerCase();
    if (useHwid && !RegExp(r'^[0-9a-f]{16}$').hasMatch(hw)) {
      snack('معرّف الجهاز يجب أن يكون 16 حرفًا (أرقام وحروف a-f)');
      return;
    }
    final exp = useExpiry
        ? DateTime(expiry.year, expiry.month, expiry.day, 23, 59, 59)
            .millisecondsSinceEpoch
        : 0;
    final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '_');
    try {
      final env = buildEnvelope(
          list: widget.list,
          name: name,
          note: note.text.trim(),
          lock: lock,
          hwid: useHwid ? hw : '',
          expiry: exp,
          noWifi: lock && noWifi,
          noRoot: lock && noRoot);
      final f = File('${Directory.systemTemp.path}/$safe.wolf');
      await f.writeAsString(jsonEncode(env));
      await Share.shareXFiles(
          [XFile(f.path, mimeType: 'application/octet-stream', name: '$safe.wolf')],
          subject: name,
          text: note.text.trim().isEmpty ? null : note.text.trim());
      if (lock && saveUnlocked) {
        final u = buildEnvelope(
            list: widget.list, name: name, note: '', lock: false);
        final f2 = File('${Directory.systemTemp.path}/${safe}_unlocked.wolf');
        await f2.writeAsString(jsonEncode(u));
        await Share.shareXFiles([
          XFile(f2.path,
              mimeType: 'application/octet-stream', name: '${safe}_unlocked.wolf')
        ], subject: '$name (نسخة غير مقفلة)');
      }
      if (mounted) Navigator.pop(context);
    } catch (_) {
      snack('تعذّر إنشاء الملف');
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = '${expiry.year}-${expiry.month.toString().padLeft(2, '0')}-${expiry.day.toString().padLeft(2, '0')}';
    return Scaffold(
      appBar: AppBar(
        title: const Text('تصدير التكوين'),
        actions: [
          IconButton(
              tooltip: 'حفظ ومشاركة',
              icon: const Icon(Icons.save_rounded, color: kCyan),
              onPressed: save),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(
          controller: fileName,
          decoration: InputDecoration(
              labelText: 'اسم الملف',
              helperText: 'سيتم تصدير ${widget.list.length} سيرفر',
              filled: true,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none)),
        ),
        const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Divider()),
        Row(children: [
          cb('قفل التكوين', lock, (v) {
            setState(() {
              lock = v;
              if (!v) {
                noWifi = false;
                noRoot = false;
                saveUnlocked = false;
              }
            });
          }),
          cb('ربط بجهاز (HWID)', useHwid, (v) => setState(() => useHwid = v)),
        ]),
        Row(children: [
          cb('منع WiFi', noWifi,
              lock ? (bool v) => setState(() => noWifi = v) : null),
          cb('منع الروت', noRoot,
              lock ? (bool v) => setState(() => noRoot = v) : null),
        ]),
        Row(children: [
          cb('تحديد انتهاء', useExpiry, (v) => setState(() => useExpiry = v)),
          cb('نسخة غير مقفلة لي', saveUnlocked,
              lock ? (bool v) => setState(() => saveUnlocked = v) : null),
        ]),
        if (useHwid)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: TextField(
              controller: hwid,
              textDirection: TextDirection.ltr,
              maxLength: 16,
              decoration: const InputDecoration(
                  labelText: 'معرّف جهاز المستلم (HWID)',
                  helperText: 'يجده المستلم في القائمة الجانبية',
                  border: OutlineInputBorder()),
            ),
          ),
        if (useExpiry)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event, color: kViolet),
            title: Text('ينتهي في $d'),
            trailing: TextButton(onPressed: pickDate, child: const Text('تغيير')),
          ),
        const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Divider()),
        TextField(
          controller: note,
          maxLines: 3,
          decoration: const InputDecoration(
              labelText: 'ملاحظة (اختياري)', border: OutlineInputBorder()),
        ),
        if (lock)
          const Padding(
            padding: EdgeInsets.only(top: 14),
            child: Text(
                'القفل يخفي الإعدادات عن المستلم ويمنعه من تعديلها أو إعادة مشاركتها داخل التطبيق.',
                style: TextStyle(fontSize: 12, color: Colors.white54)),
          ),
      ]),
    );
  }
}
