import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../providers/service_provider.dart';
import '../../models/service_model.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/account_deletion_button.dart';
import '../../services/support_service.dart';
import '../../widgets/screen_layout_body.dart';

class ClientProfileScreen extends StatefulWidget {
  const ClientProfileScreen({super.key});

  @override
  State<ClientProfileScreen> createState() => _ClientProfileScreenState();
}

class _ClientProfileScreenState extends State<ClientProfileScreen> {
  String _screenTitle = 'Perfil';
  bool _offSessionConsent = false;
  bool _offSessionConsentLoading = true;
  bool _offSessionConsentBusy = false;
  String? _offSessionConsentError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadOffSessionConsent();
    });
  }

  Future<void> _loadOffSessionConsent() async {
    if (mounted) {
      setState(() {
        _offSessionConsentLoading = true;
        _offSessionConsentError = null;
      });
    }
    try {
      final enabled = await context
          .read<ServiceProvider>()
          .getStripeOffSessionConsent();
      if (mounted) setState(() => _offSessionConsent = enabled);
    } catch (error) {
      if (mounted) {
        setState(
          () => _offSessionConsentError = error.toString().replaceFirst(
            'Exception: ',
            '',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _offSessionConsentLoading = false);
    }
  }

  Future<void> _setOffSessionConsent(bool enabled) async {
    if (_offSessionConsentBusy || _offSessionConsentLoading) return;
    if (enabled) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Autorizar cobranças automáticas?'),
          content: const Text(
            'Autorizo o VeloDireto a salvar meu cartão padrão e cobrar automaticamente os pagamentos das minhas corridas, sem pedir confirmação em cada viagem. Posso desativar esta autorização no perfil. Se mantiver a opção desligada, precisarei confirmar os pagamentos de cada corrida.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Agora não'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Autorizar'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() {
      _offSessionConsentBusy = true;
      _offSessionConsentError = null;
    });
    try {
      await context.read<ServiceProvider>().setStripeOffSessionConsent(
        enabled: enabled,
      );
      if (mounted) setState(() => _offSessionConsent = enabled);
    } catch (error) {
      if (mounted) {
        final message = error.toString().replaceFirst('Exception: ', '');
        setState(() => _offSessionConsentError = message);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) setState(() => _offSessionConsentBusy = false);
    }
  }

  Future<void> _openSupport() async {
    final subject = TextEditingController();
    final message = TextEditingController();
    final send = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Falar com suporte'),
        content: SingleChildScrollView(
          child: Column(
            children: [
              TextField(
                controller: subject,
                decoration: const InputDecoration(labelText: 'Assunto'),
              ),
              TextField(
                controller: message,
                minLines: 4,
                maxLines: 7,
                decoration: const InputDecoration(
                  labelText: 'Como podemos ajudar?',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Enviar'),
          ),
        ],
      ),
    );
    if (send != true || !mounted) return;
    try {
      await SupportService(
        () => context.read<AuthProvider>().token,
      ).createTicket(
        subject: subject.text.trim(),
        message: message.text.trim(),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Solicitação enviada ao suporte.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  Future<void> _editPersonalData() async {
    final user = context.read<AuthProvider>().user;
    final name = TextEditingController(text: user?.name ?? '');
    final phone = TextEditingController(text: user?.phone ?? '');
    final email = TextEditingController(text: user?.email ?? '');
    final save = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Dados pessoais'),
        content: SingleChildScrollView(
          child: Column(
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Nome'),
              ),
              TextField(
                controller: phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Telefone'),
              ),
              TextField(
                controller: email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'E-mail'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    if (save != true || !mounted) return;
    try {
      await context.read<AuthProvider>().updateProfile(
        name: name.text.trim(),
        phone: phone.text.trim(),
        email: email.text.trim(),
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Perfil atualizado.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  Future<void> _changePassword() async {
    final current = TextEditingController();
    final next = TextEditingController();
    final save = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Alterar senha'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: current,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Senha atual'),
            ),
            TextField(
              controller: next,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Nova senha (mínimo 8 caracteres)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Alterar'),
          ),
        ],
      ),
    );
    if (save != true || !mounted) return;
    try {
      await context.read<AuthProvider>().changePassword(
        currentPassword: current.text,
        newPassword: next.text,
      );
      if (mounted) context.go('/login');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  Future<void> _logout() async {
    await context.read<AuthProvider>().logout();
    if (mounted) context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    return Scaffold(
      backgroundColor: BrandColors.background,
      appBar: AppBar(
        title: Text(_screenTitle),
        leading: IconButton(
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/client/home');
            }
          },
          icon: const Icon(Icons.arrow_back_rounded),
        ),
      ),
      body: ScreenLayoutBody(
        screenKey: 'client_profile',
        tokenProvider: () => context.read<AuthProvider>().token,
        renderScreenTitle: false,
        onLayoutLoaded: (layout) {
          final title = layout.screenTitle;
          if (mounted && title != null && title != _screenTitle) {
            setState(() => _screenTitle = title);
          }
        },
        actions: {
          'client.profile.update': (values) async {
            await context.read<AuthProvider>().updateProfile(
              name: values['name']?.toString() ?? '',
              phone: values['phone']?.toString() ?? '',
              email: values['email']?.toString() ?? '',
            );
          },
          'client.password.change': (values) async {
            await context.read<AuthProvider>().changePassword(
              currentPassword: values['currentPassword']?.toString() ?? '',
              newPassword: values['newPassword']?.toString() ?? '',
            );
            if (context.mounted) context.go('/login');
          },
          'client.support.create': (values) async {
            await SupportService(
              () => context.read<AuthProvider>().token,
            ).createTicket(
              subject: values['subject']?.toString() ?? '',
              message: values['message']?.toString() ?? '',
            );
          },
          'auth.logout': (_) => _logout(),
          'navigation.client.history': (_) async {
            await context.push('/client/history');
          },
          'navigation.client.notifications': (_) async {
            await context.push('/client/notifications');
          },
          'navigation.client.home': (_) async {
            context.go('/client/home');
          },
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            _ProfileHeader(
              name: user?.name ?? 'Cliente',
              email: user?.email,
              phone: user?.phone,
            ),
            const SizedBox(height: 18),
            _SectionCard(
              title: 'Sua conta',
              children: [
                _ProfileTile(
                  Icons.person_outline_rounded,
                  'Dados pessoais',
                  'Nome, telefone e e-mail',
                  onTap: _editPersonalData,
                ),
                _ProfileTile(
                  Icons.lock_outline_rounded,
                  'Segurança',
                  'Senha e acesso à conta',
                  onTap: _changePassword,
                ),
                _ProfileTile(
                  Icons.notifications_none_rounded,
                  'Notificações',
                  'Preferências de avisos',
                  onTap: () => context.push('/client/notifications'),
                ),
                _ProfileTile(
                  Icons.logout_rounded,
                  'Sair',
                  'Encerrar sessão atual',
                  onTap: _logout,
                ),
              ],
            ),
            const SizedBox(height: 14),
            _SectionCard(
              title: 'Sua experiência',
              children: [
                _ProfileTile(
                  Icons.credit_card_rounded,
                  'Pagamentos',
                  'Formas de pagamento',
                  onTap: () => context.push('/client/wallet'),
                ),
                ListTile(
                  leading: Icon(
                    Icons.autorenew_rounded,
                    color: BrandColors.primary,
                  ),
                  title: const Text(
                    'Cobrança automática de corridas',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    _offSessionConsentError ??
                        (_offSessionConsent
                            ? 'Autorizada · pode ser desativada a qualquer momento'
                            : 'Desativada · confirme cada pagamento'),
                  ),
                  trailing: _offSessionConsentLoading || _offSessionConsentBusy
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Switch.adaptive(
                          value: _offSessionConsent,
                          onChanged: _offSessionConsentError == null
                              ? _setOffSessionConsent
                              : null,
                        ),
                  onTap: _offSessionConsentError == null
                      ? () => _setOffSessionConsent(!_offSessionConsent)
                      : _loadOffSessionConsent,
                ),
                _ProfileTile(
                  Icons.receipt_long_outlined,
                  'Histórico de viagens',
                  'Veja suas corridas anteriores',
                  onTap: () => context.push('/client/history'),
                ),
                _ProfileTile(
                  Icons.help_outline_rounded,
                  'Ajuda e suporte',
                  'Fale com o VeloDireto',
                  onTap: _openSupport,
                ),
              ],
            ),
            const SizedBox(height: 22),
            const Text(
              'Zona de segurança',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 6),
            const Text(
              'Para excluir sua conta, será necessário confirmar sua senha.',
              style: TextStyle(color: BrandColors.muted),
            ),
            const SizedBox(height: 8),
            const AccountDeletionButton(),
          ],
        ),
      ),
    );
  }
}

class ClientHistoryScreen extends StatefulWidget {
  const ClientHistoryScreen({super.key});

  @override
  State<ClientHistoryScreen> createState() => _ClientHistoryScreenState();
}

class _ClientHistoryScreenState extends State<ClientHistoryScreen> {
  bool _loading = true;
  String? _error;
  String _screenTitle = 'Histórico de viagens';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await context.read<ServiceProvider>().loadServices();
      } catch (e) {
        _error = e.toString().replaceFirst('Exception: ', '');
      }
      if (mounted) setState(() => _loading = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final requests = context.watch<ServiceProvider>().requests;
    return Scaffold(
      backgroundColor: BrandColors.background,
      appBar: AppBar(
        title: Text(_screenTitle),
        leading: IconButton(
          tooltip: 'Voltar',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/client/profile');
            }
          },
        ),
      ),
      body: ScreenLayoutBody(
        screenKey: 'client_history',
        tokenProvider: () => context.read<AuthProvider>().token,
        renderScreenTitle: false,
        onLayoutLoaded: (layout) {
          final title = layout.screenTitle;
          if (mounted && title != null && title != _screenTitle) {
            setState(() => _screenTitle = title);
          }
        },
        actions: {
          'navigation.client.home': (_) async {
            context.go('/client/home');
          },
        },
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(child: Text(_error!))
            : requests.isEmpty
            ? const Center(child: Text('Você ainda não fez viagens.'))
            : ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: requests.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (_, index) =>
                    _HistoryTile(request: requests[index]),
              ),
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  final ServiceRequest request;
  const _HistoryTile({required this.request});

  @override
  Widget build(BuildContext context) {
    final paymentPending =
        request.status == 'COMPLETED' &&
        request.paymentStatus != 'PAID' &&
        const {'CARD', 'PIX'}.contains(request.paymentMethod);
    final statusLabel = paymentPending
        ? 'COMPLETED • pagamento pendente'
        : request.status;

    return Card(
      child: Column(
        children: [
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.route_rounded)),
            title: Text(
              request.destAddress ?? 'Destino não informado',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              '$statusLabel • ${request.createdAt.day.toString().padLeft(2, '0')}/${request.createdAt.month.toString().padLeft(2, '0')}/${request.createdAt.year}',
            ),
            trailing: request.suggestedPrice == null
                ? null
                : Text('R\$ ${request.suggestedPrice!.toStringAsFixed(2)}'),
          ),
          if (paymentPending)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () =>
                      context.push('/client/ride-details/${request.id}'),
                  icon: const Icon(Icons.credit_card_rounded),
                  label: const Text('Retomar pagamento com cartão'),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  final String name;
  final String? email;
  final String? phone;

  const _ProfileHeader({required this.name, this.email, this.phone});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(24),
      boxShadow: const [
        BoxShadow(
          color: Color(0x14000000),
          blurRadius: 14,
          offset: Offset(0, 5),
        ),
      ],
    ),
    child: Row(
      children: [
        const CircleAvatar(
          radius: 32,
          backgroundColor: Colors.white,
          child: Icon(
            Icons.person_rounded,
            size: 34,
            color: BrandColors.primary,
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
              if (email != null && email!.isNotEmpty)
                Text(email!, style: const TextStyle(color: BrandColors.muted)),
              if (phone != null && phone!.isNotEmpty)
                Text(phone!, style: const TextStyle(color: BrandColors.muted)),
            ],
          ),
        ),
      ],
    ),
  );
}

class _SectionCard extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _SectionCard({required this.title, required this.children});

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 4),
          child: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w900),
          ),
        ),
        ...children,
      ],
    ),
  );
}

class _ProfileTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  const _ProfileTile(this.icon, this.title, this.subtitle, {this.onTap});

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, color: BrandColors.primary),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
    subtitle: Text(subtitle),
    trailing: const Icon(Icons.chevron_right_rounded),
    onTap:
        onTap ??
        () => ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$title ainda não está disponível.')),
        ),
  );
}
