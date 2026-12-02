import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../common.dart';
import '../../models/platform_model.dart';
import 'peer_tab_page.dart';

// Agenda Toptek: HTTPS only, using the configured API server.
class ToptekAgendaTabs extends StatefulWidget {
  const ToptekAgendaTabs({super.key});
  @override
  State<ToptekAgendaTabs> createState() => _ToptekAgendaTabsState();
}
class _ToptekAgendaTabsState extends State<ToptekAgendaTabs> {
  int _index = 0;
  @override
  Widget build(BuildContext context) => Column(children: [
    Row(children: [
      TextButton(onPressed: () => setState(() => _index = 0), child: Text('Computadores', style: TextStyle(fontWeight: _index == 0 ? FontWeight.bold : FontWeight.normal))),
      TextButton(onPressed: () => setState(() => _index = 1), child: Text('Agenda Toptek', style: TextStyle(fontWeight: _index == 1 ? FontWeight.bold : FontWeight.normal))),
    ]),
    Expanded(child: IndexedStack(index: _index, children: const [PeerTabPage(), ToptekAgenda()])),
  ]);
}
class ToptekAgenda extends StatefulWidget {
  const ToptekAgenda({super.key});
  @override
  State<ToptekAgenda> createState() => _ToptekAgendaState();
}
class _AgendaError implements Exception {
  final int status;
  const _AgendaError(this.status);
}
class _AgendaConfigError implements Exception {
  const _AgendaConfigError();
}
class _ToptekAgendaState extends State<ToptekAgenda> {
  final _client = http.Client();
  final _user = TextEditingController();
  final _password = TextEditingController();
  final _search = TextEditingController();
  String _token = '', _name = '', _message = '';
  bool _busy = false, _ready = false;
  Timer? _timer;
  Uri? _sessionServer;
  List<Map<String, dynamic>> _companies = [], _computers = [];
  Future<Uri> _configuredServer() async {
    final value = (await bind.mainGetOption(key: 'api-server')).trim();
    final uri = Uri.tryParse(value);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) {
      throw const _AgendaConfigError();
    }
    return uri.replace(path: uri.path.replaceFirst(RegExp(r'/+$'), ''));
  }
  Future<dynamic> _api(String path, {Map<String, dynamic>? body, String? token, Uri? server}) async {
    final base = server ?? _sessionServer;
    if (base == null) throw const _AgendaConfigError();
    final uri = base.replace(path: '${base.path}$path');
    final credential = token ?? _token;
    final req = http.Request(body == null ? 'GET' : 'POST', uri)
      ..followRedirects = false
      ..headers.addAll({'Content-Type': 'application/json',
        if (credential.isNotEmpty) 'Authorization': 'Bearer $credential'});
    if (body != null) req.body = jsonEncode(body);
    final response = await (() async {
      return http.Response.fromStream(await _client.send(req));
    })().timeout(const Duration(seconds: 5));
    if (response.statusCode != 200) throw _AgendaError(response.statusCode);
    return jsonDecode(utf8.decode(response.bodyBytes));
  }
  void _clear(String message) {
    _timer?.cancel();
    _token = ''; _name = ''; _ready = false;
    _sessionServer = null;
    _companies = []; _computers = []; _message = message;
    _password.clear(); _search.clear();
  }
  String _error(Object e) {
    if (e is _AgendaConfigError) {
      return 'Configure um endereço HTTPS válido em Servidor da API.';
    }
    if (e is _AgendaError) {
      if (e.status == 401) return 'Usuário ou senha inválidos / sessão encerrada.';
      if (e.status == 403) return 'Acesso negado.';
      if (e.status == 429) return 'Muitas tentativas. Aguarde alguns minutos.';
    }
    return 'Agenda indisponível. Verifique o Servidor da API, a conexão e o certificado HTTPS.';
  }
  Future<void> _login() async {
    if (_busy || _user.text.trim().isEmpty || _password.text.isEmpty) return;
    setState(() { _busy = true; _message = ''; });
    try {
      final server = await _configuredServer();
      if (!mounted) return;
      _sessionServer = server;
      final result = await _api('/api/login', body: {'username': _user.text.trim(), 'password': _password.text}, token: '');
      if (!mounted) return;
      _token = result['access_token'] as String;
      _name = (result['user']['display_name'] ?? result['user']['name']).toString();
      await _load();
      if (mounted && _token.isNotEmpty) {
        _timer = Timer.periodic(const Duration(seconds: 15), (_) => _refresh());
      }
    } catch (e) {
      if (mounted) setState(() => _clear(_error(e)));
    } finally {
      if (mounted) { _password.clear(); setState(() => _busy = false); }
    }
  }
  Future<void> _load() async {
    final token = _token;
    await _api('/api/currentUser', body: {}, token: token);
    final companies = (await _api('/agenda/companies', token: token) as List).cast<Map<String, dynamic>>();
    final computers = (await _api('/agenda/computers', token: token) as List).cast<Map<String, dynamic>>();
    if (!mounted || token != _token) return;
    setState(() { _companies = companies; _computers = computers; _ready = true; _message = ''; });
  }
  Future<void> _refresh({String? remoteId}) async {
    if (_busy || _token.isEmpty) return;
    setState(() => _busy = true);
    try {
      await _load();
      if (mounted && remoteId != null && _ready && _computers.any((p) => p['remote_id'] == remoteId && _companies.any((c) => c['id'] == p['company']))) {
        connect(context, remoteId);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (e is _AgendaError && (e.status == 401 || e.status == 403)) {
          _clear('Sessão encerrada. Entre novamente.');
        } else {
          _ready = false; _companies = []; _computers = []; _message = _error(e);
        }
      });
    } finally { if (mounted) setState(() => _busy = false); }
  }
  Future<void> _logout() async {
    if (_busy) return;
    final token = _token;
    final server = _sessionServer;
    setState(() { _clear(''); _busy = true; });
    try { await _api('/api/logout', body: {}, token: token, server: server); }
    catch (_) { if (mounted) setState(() => _message = 'Sessão local encerrada; servidor não confirmou a saída.'); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  @override
  void dispose() {
    _timer?.cancel(); _client.close();
    _user.dispose(); _password.dispose(); _search.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final q = _search.text.toLowerCase();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_busy) const LinearProgressIndicator(),
      if (_message.isNotEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(_message)),
      if (_token.isEmpty) Expanded(child: ListView(padding: const EdgeInsets.all(12), children: [
        const Text('Agenda Toptek — Acesso profissional'),
        TextField(controller: _user, enabled: !_busy, decoration: const InputDecoration(labelText: 'Usuário')),
        TextField(controller: _password, enabled: !_busy, obscureText: true, decoration: const InputDecoration(labelText: 'Senha'), onSubmitted: (_) => _login()),
        const SizedBox(height: 12), ElevatedButton(onPressed: _busy ? null : _login, child: const Text('Entrar')),
      ])) else ...[
        Row(children: [Expanded(child: Text(_name, overflow: TextOverflow.ellipsis)),
          IconButton(tooltip: 'Atualizar', onPressed: _busy ? null : () => _refresh(), icon: const Icon(Icons.refresh)),
          TextButton(onPressed: _busy ? null : _logout, child: const Text('Sair'))]),
        TextField(controller: _search, onChanged: (_) => setState(() {}), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Pesquisar empresa, computador ou ID')),
        Expanded(child: ListView(children: [
          if (_ready && _companies.isEmpty) const Text('Nenhuma empresa autorizada.'),
          for (final c in _companies) ...[
            if (c['name'].toString().toLowerCase().contains(q) || _computers.any((p) => p['company'] == c['id'] && _matches(c,p,q))) ...[
              Padding(padding: const EdgeInsets.all(8), child: Text(c['name'].toString(), style: const TextStyle(color: Color(0xffff861c), fontWeight: FontWeight.bold))),
              for (final p in _computers.where((p) => p['company'] == c['id'] && _matches(c,p,q)))
                ListTile(leading: const Icon(Icons.computer), title: Text(p['name'].toString()), subtitle: Text('${p['department']} | ID: ${p['remote_id']}'), trailing: TextButton(onPressed: !_ready || _busy ? null : () => _refresh(remoteId: p['remote_id'] as String), child: const Text('Conectar'))),
            ],
          ],
        ])),
      ],
    ]);
  }
  bool _matches(Map<String,dynamic> c, Map<String,dynamic> p, String q) => '${c['name']} ${p['name']} ${p['department']} ${p['remote_id']} ${p['notes']}'.toLowerCase().contains(q);
}
