import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/features/scanner/storage_service.dart';

/// Ecrã de permissões just-in-time (JIT).
///
/// Explica o propósito de cada permissão, permite acesso parcial e recusa
/// sem bloquear toda a app. Mostra fontes já acessíveis e não autorizadas.
class PermissionsScreen extends StatefulWidget {
  const PermissionsScreen({super.key});

  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends State<PermissionsScreen> {
  Map<String, dynamic>? _permissions;
  bool _loading = true;
  bool _requesting = false;

  @override
  void initState() {
    super.initState();
    _loadPermissions();
  }

  Future<void> _loadPermissions() async {
    try {
      final perms = await StorageService.checkMediaPermissions();
      setState(() {
        _permissions = perms;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _loading = false;
      });
    }
  }

  Future<void> _requestPermissions() async {
    setState(() => _requesting = true);
    try {
      final result = await StorageService.requestMediaPermissionsAndWait();
      final state = result['state'];
      if (state is Map) {
        setState(() => _permissions = state.map(
              (key, value) => MapEntry(key.toString(), value),
            ));
      } else {
        await _loadPermissions();
      }
    } finally {
      setState(() => _requesting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Permissões de armazenamento')),
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Aceder aos seus ficheiros',
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'A Espaceiro precisa de permissão para listar os ficheiros a que tem '
              'acesso autorizado no dispositivo. Isto inclui imagens, vídeos e '
              'áudios partilhados via MediaStore.',
              style: TextStyle(color: AppColors.textSecondary, height: 1.5),
            ),
            const SizedBox(height: 24),

            // Explicação do que é e não é acedido
            Card(
              color: AppColors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: AppColors.border),
              ),
              child: const Padding(
                padding: EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'O que a Espaceiro pode aceder:',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    SizedBox(height: 8),
                    Text('• Imagens, vídeos e áudio indexados pelo MediaStore'),
                    Text('• Multimédia do WhatsApp indexada pelo MediaStore'),
                    SizedBox(height: 16),
                    Text(
                      'O que a Espaceiro NÃO acede:',
                      style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.error),
                    ),
                    SizedBox(height: 8),
                    Text('• Conversas ou bases de dados privadas do WhatsApp'),
                    Text('• Dados internos de outras aplicações'),
                    Text('• /Android/data de outras apps'),
                    Text('• Ficheiros sem o seu consentimento explícito'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),

            // Estado das permissões
            if (_loading)
              const Center(child: CircularProgressIndicator())
            else if (_permissions != null) ...[
              const Text(
                'Estado atual:',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              const SizedBox(height: 12),
              _PermissionRow(
                label: 'Imagens',
                granted: _permissions!['granted'] == true,
                limited: _permissions!['limited'] == true,
                denied: _permissions!['denied'] == true,
                apiLevel: _permissions!['apiLevel'],
              ),
              const SizedBox(height: 8),
              Text(
                'Nível da API Android: ${_permissions!['apiLevel']}',
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 20),

              if (_permissions!['granted'] == true ||
                  _permissions!['limited'] == true)
                Column(
                  children: [
                    Text(
                      _permissions!['limited'] == true
                          ? 'Acesso parcial: a Espaceiro só vê os itens que '
                              'autorizou no sistema.'
                          : 'Permissões concedidas. Pode continuar para '
                              'analisar o armazenamento.',
                      style: TextStyle(
                        color: _permissions!['limited'] == true
                            ? AppColors.warning
                            : AppColors.success,
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          context.go('/scan');
                        },
                        icon: const Icon(Icons.storage),
                        label: const Text('Analisar armazenamento'),
                      ),
                    ),
                  ],
                )
              else
                Column(
                  children: [
                    if (_permissions!['denied'] == true) ...[
                      const Text(
                        'Algumas permissões foram negadas. A app funcionará em modo limitado.',
                        style: TextStyle(color: AppColors.warning),
                      ),
                      const SizedBox(height: 16),
                    ],
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: _requesting ? null : _requestPermissions,
                        icon: const Icon(Icons.lock_open),
                        label: Text(_requesting ? 'A solicitar...' : 'Conceder permissões'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: () {
                        // Continuar sem permissões de mídia; o dashboard
                        // mostra o estado vazio e oferece SAF/definições.
                        context.go('/dashboard');
                      },
                      child: const Text('Continuar em modo limitado'),
                    ),
                  ],
                ),
            ],
          ],
          ),
        ),
      ),
    );
  }
}

class _PermissionRow extends StatelessWidget {
  final String label;
  final bool granted;
  final bool limited;
  final bool denied;
  final int apiLevel;

  const _PermissionRow({
    required this.label,
    required this.granted,
    required this.limited,
    required this.denied,
    required this.apiLevel,
  });

  Color get _color {
    if (granted) return AppColors.success;
    if (limited) return AppColors.warning;
    if (denied) return AppColors.error;
    return AppColors.warning;
  }

  String get _status {
    if (granted) return 'Concedido';
    if (limited) return 'Parcial';
    if (denied) return 'Negado';
    return 'Pendente';
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: _color,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            '$label${apiLevel >= 33 ? ' (Android 13+)' : ''}',
            style: const TextStyle(fontSize: 14),
          ),
        ),
        Text(
          _status,
          style: TextStyle(
            color: _color,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
}
