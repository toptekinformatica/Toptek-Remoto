import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../common.dart';
import '../../consts.dart';
import '../../models/platform_model.dart';
import 'peer_tab_page.dart';

// Agenda Toptek: HTTPS only, using the configured API server.
class ToptekAgendaTabs extends StatefulWidget {
  const ToptekAgendaTabs({super.key});
  @override
  State<ToptekAgendaTabs> createState() => _ToptekAgendaTabsState();
}
class _ToptekAgendaTabsState extends State<ToptekAgendaTabs> {
  int _index = isMobile ? 1 : 0;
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
  final Map<String, bool> _online = {};
  final Map<String, DateTime> _seen = {};
  static const _onlineEvent = 'callback_query_onlines';
  static const _onlineHandler = 'toptek_agenda';
  @override
  void initState() {
    super.initState();
    platformFFI.registerEventHandler(_onlineEvent, _onlineHandler, (evt) async {
      if (!mounted || !_ready || _token.isEmpty) return;
      final allowed = _computers.map((p) => p['remote_id'].toString()).toSet();
      setState(() {
        for (final entry in {'onlines': true, 'offlines': false}.entries) {
          for (final id in (evt[entry.key]?.toString() ?? '').split(',')) {
            if (allowed.contains(id)) { _online[id] = entry.value; _seen[id] = DateTime.now(); }
          }
        }
      });
    });
  }
  void _queryStatus() {
    final ids = _computers.where((p) => _companies.any((c) => c['id'] == p['company'])).map((p) => p['remote_id'].toString()).where((id) => id.isNotEmpty).toSet();
    _online.removeWhere((id, _) => !ids.contains(id));
    _seen.removeWhere((id, _) => !ids.contains(id));
    if (ids.isNotEmpty) bind.queryOnlines(ids: ids.toList());
  }
  bool? _status(String id) => _seen[id] == null || DateTime.now().difference(_seen[id]!) > const Duration(seconds: 45) ? null : _online[id];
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
    _companies = []; _computers = []; _online.clear(); _seen.clear(); _message = message;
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
    _queryStatus();
  }
  Future<void> _refresh({String? remoteId, String action = 'connect'}) async {
    if (_busy || _token.isEmpty) return;
    setState(() => _busy = true);
    try {
      await _load();
      if (mounted && remoteId != null && _ready && _computers.any((p) => p['remote_id'] == remoteId && _companies.any((c) => c['id'] == p['company']))) {
        await _perform(remoteId, action);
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
  Future<void> _perform(String id, String action) async {
    if (action == 'shortcut') { bind.mainCreateShortcut(id: id); return; }
    if (action == 'forget') { await bind.mainForgetPassword(id: id); return; }
    if (action == 'favorite') {
      final favs = (await bind.mainGetFav()).toList();
      if (!favs.contains(id)) { favs.add(id); await bind.mainStoreFav(favs: favs); bind.mainLoadFavPeers(); }
      return;
    }
    if (action == 'relay') {
      final current = option2bool(kOptionForceAlwaysRelay, await bind.mainGetPeerOption(id: id, key: kOptionForceAlwaysRelay));
      await bind.mainSetPeerOption(id: id, key: kOptionForceAlwaysRelay, value: bool2option(kOptionForceAlwaysRelay, !current));
      return;
    }
    if (action == 'admin') setEnvTerminalAdmin();
    if (!mounted) return;
    connect(context, id,
      isFileTransfer: action == 'files',
      isViewCamera: action == 'camera',
      isTerminal: action == 'terminal' || action == 'admin',
      isTcpTunneling: action == 'tcp',
      isRDP: action == 'rdp',
      loginMethod: action == 'approval' ? 'request-approval' : '');
  }
  Widget _computerTile(Map<String, dynamic> p) {
    final id = p['remote_id'].toString();
    final status = _status(id);
    final enabled = _ready && !_busy;
    final actions = <String, String>{
      'connect': 'Conectar', 'files': 'Transferir arquivos',
      'camera': 'Visualizar câmera', 'terminal': 'Terminal (beta)',
      if (isWindows) 'admin': 'Terminal como administrador (beta)',
      if (isDesktop) 'tcp': 'Tunelamento TCP',
      if (isWindows) 'rdp': 'RDP',
      'approval': 'Solicitar aprovação',
      'relay': 'Alternar uso obrigatório de relay',
      if (isWindows) 'shortcut': 'Criar atalho na Área de Trabalho',
      'forget': 'Limpar senha salva', 'favorite': 'Adicionar aos favoritos locais',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      child: Material(
        color: Theme.of(context).colorScheme.onSurface.withOpacity(0.05),
        borderRadius: BorderRadius.circular(4),
        child: ListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          onTap: isMobile && enabled ? () => _refresh(remoteId: id) : null,
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          minLeadingWidth: 28,
          horizontalTitleGap: 8,
          leading: Tooltip(
            message: status == null ? 'Verificando' : status ? 'Online' : 'Offline',
            child: Stack(clipBehavior: Clip.none, children: [
              const Icon(Icons.computer, size: 24),
              Positioned(right: -3, bottom: -2, child: Container(width: 9, height: 9,
                decoration: BoxDecoration(shape: BoxShape.circle,
                  color: status == null ? Colors.grey : status ? Colors.green : Colors.orange))),
            ]),
          ),
          title: Text(p['name'].toString(), maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text('${p['department']?.toString().trim().isNotEmpty == true ? "${p['department']} | " : ""}ID: $id', maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            if (isMobile)
              IconButton(tooltip: 'Conectar', onPressed: enabled ? () => _refresh(remoteId: id) : null, icon: const Icon(Icons.play_arrow_rounded))
            else
              TextButton(onPressed: enabled ? () => _refresh(remoteId: id) : null, child: const Text('Conectar')),
            PopupMenuButton<String>(
              enabled: enabled,
              tooltip: 'Mais opções',
              onSelected: (action) async {
                if (action == 'forget') {
                  final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
                    title: const Text('Limpar senha salva?'),
                    content: const Text('A senha local deste computador será esquecida.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
                      TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirmar')),
                    ],
                  ));
                  if (confirmed != true || !mounted) return;
                }
                await _refresh(remoteId: id, action: action);
              },
              itemBuilder: (_) => actions.entries.map((e) => PopupMenuItem<String>(value: e.key, child: Text(e.value))).toList(),
            ),
          ]),
        ),
      ),
    );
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
    platformFFI.unregisterEventHandler(_onlineEvent, _onlineHandler);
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
        if (isMobile) ...[
          Center(child: Image.asset('assets/toptek-mobile-icon.png', width: 112, height: 112)),
          const SizedBox(height: 16),
          const Center(child: Text('Agenda Toptek', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Color(0xffff861c)))),
          const Center(child: Text('Acesso profissional')),
          const SizedBox(height: 20),
        ] else const Text('Agenda Toptek — Acesso profissional'),
        TextField(controller: _user, enabled: !_busy, autocorrect: false, enableSuggestions: false, decoration: const InputDecoration(labelText: 'Usuário')),
        TextField(controller: _password, enabled: !_busy, obscureText: true, autocorrect: false, enableSuggestions: false, decoration: const InputDecoration(labelText: 'Senha'), onSubmitted: (_) => _login()),
        const SizedBox(height: 12), ElevatedButton(onPressed: _busy ? null : _login, style: isMobile ? ElevatedButton.styleFrom(backgroundColor: const Color(0xffff861c), foregroundColor: Colors.black, minimumSize: const Size.fromHeight(48)) : null, child: const Text('Entrar')),
      ])) else ...[
        Row(children: [Expanded(child: Text(_name, overflow: TextOverflow.ellipsis)),
          IconButton(tooltip: 'Atualizar', onPressed: _busy ? null : () => _refresh(), icon: const Icon(Icons.refresh)),
          TextButton(onPressed: _busy ? null : _logout, child: const Text('Sair'))]),
        TextField(controller: _search, onChanged: (_) => setState(() {}), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Pesquisar empresa, computador ou ID')),
        Expanded(child: ListView(children: [
          if (_ready && _companies.isEmpty) const Text('Nenhuma empresa autorizada.'),
          for (final c in _companies) ...[
            if (c['name'].toString().toLowerCase().contains(q) || _computers.any((p) => p['company'] == c['id'] && _matches(c,p,q))) ...[
              Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3), child: Text(c['name'].toString(), style: const TextStyle(color: Color(0xffff861c), fontWeight: FontWeight.bold))),
              for (final p in _computers.where((p) => p['company'] == c['id'] && _matches(c,p,q)))
                _computerTile(p),
            ],
          ],
        ])),
      ],
    ]);
  }
  bool _matches(Map<String,dynamic> c, Map<String,dynamic> p, String q) => '${c['name']} ${p['name']} ${p['department']} ${p['remote_id']} ${p['notes']}'.toLowerCase().contains(q);
}
