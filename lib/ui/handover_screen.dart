import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:horizont/horizont.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:pdf/widgets.dart' as pw show Barcode, BarcodeBar;
import 'package:url_launcher/url_launcher.dart';

import '../catalog_store.dart';
import '../export/customer_file.dart';
import '../export/diagnostics_bundle.dart';
import '../export/handover_package.dart';
import '../knx/knx_tunnel.dart';
import '../knx/secure/keyring_store.dart';
import '../knx/secure/package_crypto.dart';
import '../knx/telegram.dart';
import '../l10n/locale_controller.dart';
import '../model/annotation.dart';
import '../model/company.dart';
import '../model/customer.dart';
import '../model/customer_transfer.dart';
import '../model/handover.dart';
import '../model/incoming_file.dart';
import '../model/installation.dart';
import '../model/plan.dart';
import '../model/send_scheduler.dart';
import '../model/telegram_log.dart';
import '../theme/app_icons.dart';
import '../theme/palette.dart';
import '../theme/tokens.dart';
import 'common.dart';
import 'company_screen.dart';
import 'customer_transfer_screen.dart';
import 'customers_screen.dart';
import 'figure_box.dart';
import 'home_plan/home_plan_screen.dart' show openHomePlanFile;
import 'plan_screen.dart';
import '../platform/secret_clipboard.dart';

/// Share where a share menu exists, otherwise save or download.
Future<void> _deliver(BuildContext context, Uint8List bytes, String name, {Rect? origin}) => kIsWeb
    ? saveBytes(context, bytes, name, mimeType: 'application/octet-stream')
    : shareFile(context, bytes, name, 'application/octet-stream', origin: origin);

/// Opens "Übergabepaket" (handover package) as a wizard.
Future<bool> showHandover(BuildContext context) => showHorizontWizard(context, const HandoverScreen());

/// Creates a handover package (Pro) as a wizard ([HorizontWizard]): one file for the customer's
/// app, optionally with KNX Secure keys; a protected file gets a second step with its password
/// as a QR code. The last step creates and shares.
class HandoverScreen extends StatefulWidget {
  const HandoverScreen({super.key});

  @override
  State<HandoverScreen> createState() => _HandoverScreenState();
}

class _HandoverScreenState extends State<HandoverScreen> {
  bool _keys = false;
  bool _protect = false;
  String _password = generatePackagePassword();

  /// Keys never leave without a password.
  bool get _encrypted => _keys || _protect;

  /// Returns what went wrong, for the wizard's status line; `null` when the file is out.
  Future<String?> _create() async {
    try {
      final package = await buildHandover(includeKeys: _keys);
      final bytes = await packageToFile(package, password: _encrypted ? _password : null);
      unawaited(CustomerStore.instance.note(VisitKind.handover));
      if (!mounted) return null;
      await _deliver(
        context,
        bytes,
        fileName(s.handoverFilePrefix(package.installationName), handoverExtension),
        origin: rectOf(context),
      );
      return null;
    } on Object catch (e) {
      debugPrint('Übergabepaket: $e');
      return s.exportFailedGeneric;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hz = context.hz;
    final catalog = CatalogStore.instance.catalog;
    final keys = KeyringStore.instance;
    final company = CompanyStore.instance;
    final muted = theme.textTheme.bodySmall?.copyWith(color: hz.textMuted);
    // A Material of its own: the wizard also stands alone as a page (tests), not only in the dialog.
    return Material(
      color: hz.surface,
      child: ListenableBuilder(
        listenable: company,
        builder: (context, _) {
          final ready = company.company.isSet && !catalog.isEmpty;
          return HorizontWizard(
            title: s.handoverTitle,
            // Short: the wizard's foot holds "Back" beside it, also on a narrow phone.
            finishLabel: s.handoverCreateShort,
            stepOf: s.wizardStepOf,
            steps: [
              HorizontWizardStep(
                title: s.handoverContents,
                subtitle: s.handoverShort,
                canContinue: ready,
                onContinue: _encrypted ? null : _create,
                content: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!company.company.isSet) ...[
                      HorizontNotice(
                        HorizontStatus.warning,
                        action: TextButton(
                          onPressed: () =>
                              Navigator.of(context)
                                  .push(MaterialPageRoute<void>(builder: (_) => const CompanyScreen())),
                          child: Text(s.companyTitle),
                        ),
                        child: Text(s.handoverNeedsCompany),
                      ),
                      const SizedBox(height: Gap.item),
                    ],
                    if (catalog.isEmpty) ...[
                      HorizontNotice(HorizontStatus.warning, child: Text(s.handoverNoProject)),
                      const SizedBox(height: Gap.item),
                    ],
                    RowCard(
                      children: [
                        CardRow(
                          title: s.handoverProject,
                          meta: [
                            if (catalog.devices.isNotEmpty) s.deviceCount(catalog.devices.length),
                            s.groupAddressCount(catalog.length),
                            InstallationStore.instance.active.gateway?.address ?? s.handoverNoGateway,
                          ].join(metaSeparator),
                        ),
                        if (keys.loaded)
                          SwitchRow(
                            title: s.handoverIncludeKeys,
                            meta: s.handoverIncludeKeysHint,
                            value: _keys,
                            onChanged: (v) => setState(() => _keys = v),
                          ),
                        SwitchRow(
                          title: s.handoverProtect,
                          value: _encrypted,
                          onChanged: _keys ? null : (v) => setState(() => _protect = v),
                        ),
                      ],
                    ),
                    const SizedBox(height: Gap.inner),
                    Text(s.handoverExplain, style: muted),
                  ],
                ),
              ),
              if (_encrypted)
                HorizontWizardStep(
                  title: s.handoverPassword,
                  subtitle: s.handoverPasswordHint,
                  canContinue: ready,
                  onContinue: _create,
                  content: PasswordCard(
                    password: _password,
                    onNew: () => setState(() => _password = generatePackagePassword()),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// The password of a protected file: QR code, the password as text, copy and a new one. The QR
/// code stands above the text on a phone and beside it where the card is wide enough.
class PasswordCard extends StatelessWidget {
  const PasswordCard({super.key, required this.password, required this.onNew});

  final String password;

  /// Asks for another password.
  final VoidCallback onNew;

  /// From this inner width on the password fits beside the QR code.
  static const _sideBySide = 560.0;

  @override
  Widget build(BuildContext context) => SectionCard(
    child: LayoutBuilder(
      builder: (context, box) {
        final beside = box.maxWidth >= _sideBySide;
        final text = SelectableText(
          password,
          textAlign: beside ? TextAlign.start : TextAlign.center,
          style: context.mono(Theme.of(context).textTheme.bodyLarge),
        );
        final actions = Wrap(
          alignment: beside ? WrapAlignment.start : WrapAlignment.center,
          spacing: HzSpace.s8,
          children: [
            TextButton.icon(
              onPressed: () => unawaited(copySecret(password)),
              icon: const Icon(AppIcons.copy, size: HzIconSize.row),
              label: Text(s.handoverCopyPassword),
            ),
            TextButton(onPressed: onNew, child: Text(s.handoverNewPassword)),
          ],
        );
        if (!beside) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(child: PasswordQr(data: password)),
              const SizedBox(height: Gap.item),
              text,
              const SizedBox(height: Gap.item),
              actions,
            ],
          );
        }
        return Row(
          spacing: Gap.section,
          children: [
            PasswordQr(data: password),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                spacing: Gap.item,
                children: [text, actions],
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// QR code of a short text, always dark on white so cameras can read it.
class PasswordQr extends StatelessWidget {
  const PasswordQr({super.key, required this.data, this.size = 200});

  final String data;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: s.handoverQrLabel,
    image: true,
    child: ExcludeSemantics(
      child: Container(
        color: const Color(0xFFFFFFFF),
        padding: const EdgeInsets.all(HzSpace.s12),
        child: CustomPaint(size: Size.square(size), painter: _QrPainter(data)),
      ),
    ),
  );
}

class _QrPainter extends CustomPainter {
  const _QrPainter(this.data);

  final String data;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xFF000000);
    for (final e in pw.Barcode.qrCode().make(data, width: size.width, height: size.height)) {
      if (e is pw.BarcodeBar && e.black) {
        canvas.drawRect(Rect.fromLTWH(e.left, e.top, e.width, e.height), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.data != data;
}

/// Scanning only on phones and tablets: the macOS app has no camera permission.
bool get _canScan => !kIsWeb && const {TargetPlatform.android, TargetPlatform.iOS}.contains(defaultTargetPlatform);

class _PasswordScanScreen extends StatefulWidget {
  const _PasswordScanScreen();

  @override
  State<_PasswordScanScreen> createState() => _PasswordScanScreenState();
}

class _PasswordScanScreenState extends State<_PasswordScanScreen> {
  final _controller = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  bool _done = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(s.handoverScanTitle)),
    body: MobileScanner(
      controller: _controller,
      onDetect: (capture) {
        final text = capture.barcodes.firstOrNull?.rawValue;
        if (_done || text == null || text.isEmpty) return;
        _done = true;
        Navigator.pop(context, text);
      },
      errorBuilder: (context, error) => Center(
        child: HorizontEmptyHint(text: scannerProblem(error), status: HorizontStatus.warning),
      ),
    ),
  );
}

/// Package password: type it in or scan the QR code.
class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.wrong});

  final bool wrong;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    final text = await Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => const _PasswordScanScreen()));
    if (text != null && mounted) Navigator.pop(context, text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog.adaptive(
    title: Text(s.handoverPassword),
    content: Material(
      type: MaterialType.transparency,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Gap.item,
        children: [
          if (widget.wrong) Text(s.handoverWrongPassword, style: TextStyle(color: context.hz.critical)),
          TextField(
            controller: _c,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            style: context.hzTheme.field,
            decoration: InputDecoration(labelText: s.handoverPassword),
            onSubmitted: (v) => Navigator.pop(context, v),
          ),
          if (_canScan)
            OutlinedButton.icon(
              onPressed: _scan,
              icon: const Icon(AppIcons.qrScan, size: HzIconSize.row),
              label: Text(s.handoverScanTitle),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: Text(s.commonCancel)),
      TextButton(onPressed: () => Navigator.pop(context, _c.text), child: Text(s.handoverOpen)),
    ],
  );
}

/// Text for a package error.
String packageProblemText(PackageProblem p) => switch (p) {
  PackageProblem.corrupt => s.packageCorrupt,
  PackageProblem.newer => s.packageNewer,
  PackageProblem.tooLarge => s.zipTooLarge,
  PackageProblem.wrongPassword => s.handoverWrongPassword,
};

/// File picker for a handover package or fault report.
Future<void> pickPackageFile(BuildContext context) async {
  final colors = context.hz;
  final messenger = ScaffoldMessenger.of(context);
  final file = await FilePicker.pickFile(type: FileType.any);
  if (file == null || !context.mounted) return;
  final Uint8List bytes;
  try {
    bytes = await file.readAsBytes();
  } on Object catch (e) {
    debugPrint('Datei nicht gelesen: $e');
    messenger.showSnackBar(horizontMessageSnackBar(colors, s.actionFailed, status: HorizontStatus.critical));
    return;
  }
  if (!context.mounted) return;
  if (!await openPackageFile(context, bytes)) {
    messenger.showSnackBar(horizontMessageSnackBar(colors, s.packageCorrupt, status: HorizontStatus.critical));
  }
}

/// File handed to the app by the system (mail, AirDrop, file manager): same
/// path as the file picker. Untrusted input; every error ends as a message.
Future<void> openIncomingFile(BuildContext context, IncomingFile file) async {
  final colors = context.hz;
  final messenger = ScaffoldMessenger.of(context);
  void problem(String text) =>
      messenger.showSnackBar(horizontMessageSnackBar(colors, text, status: HorizontStatus.critical));
  switch (file) {
    case IncomingBytes(:final bytes):
      try {
        if (!await openPackageFile(context, bytes)) problem(s.packageCorrupt);
      } on Object catch (e) {
        debugPrint('Geöffnete Datei: $e');
        problem(s.packageCorrupt);
      }
    case IncomingRefused(problem: IncomingProblem.tooLarge):
      problem(s.packageTooLarge);
    case IncomingRefused(problem: IncomingProblem.unreadable):
      problem(s.packageUnreadable);
  }
}

/// Opens a package in the right place. `false` if it is not one; all other
/// errors end as a message.
Future<bool> openPackageFile(BuildContext context, Uint8List bytes) async {
  switch (packageKindOf(bytes)) {
    case PackageKind.handover:
      await _importHandover(context, bytes);
      return true;
    case PackageKind.faultReport:
      await _receiveReport(context, bytes);
      return true;
    case PackageKind.customerFile:
      await _importCustomerFile(context, bytes);
      return true;
    case null:
      // The home planner's package (commercial part; always false in the public source).
      return openHomePlanFile(context, bytes);
  }
}

Future<void> _importHandover(BuildContext context, Uint8List bytes) async {
  final colors = context.hz;
  final messenger = ScaffoldMessenger.of(context);
  void say(String text, HorizontStatus status) =>
      messenger.showSnackBar(horizontMessageSnackBar(colors, text, status: status));
  final installations = InstallationStore.instance;
  final tunnel = SendScheduler.instance.tunnel;
  if (installations.switchable && tunnel != null && tunnel.state.value != TunnelState.disconnected) {
    return say(s.diagImportDisconnect, HorizontStatus.warning);
  }
  final HandoverManifest manifest;
  try {
    manifest = HandoverPackage.readManifest(bytes);
  } on PackageException catch (e) {
    return say(packageProblemText(e.problem), HorizontStatus.critical);
  }
  if (!await unlock(context, Feature.handoverReceive) || !context.mounted) return;
  final company = manifest.contact.name.isEmpty ? s.handoverUnknownCompany : manifest.contact.name;
  final replaceAddon = !installations.switchable && !CatalogStore.instance.catalog.isEmpty;
  final ok = await showAdaptiveDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog.adaptive(
      title: Text(s.handoverImportTitle(company)),
      content: Text(
        [
          manifest.installationName,
          [s.groupAddressCount(manifest.groups), if (manifest.devices > 0) s.deviceCount(manifest.devices)].join(' · '),
          if (manifest.hasKeys) s.handoverImportKeys,
          if (replaceAddon) s.handoverImportReplaces,
        ].join('\n'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(s.commonCancel)),
        TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(s.handoverOpen)),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  var wrong = false;
  while (true) {
    if (!context.mounted) return;
    String? password;
    if (manifest.encrypted) {
      password = await showAdaptiveDialog<String>(
        context: context,
        builder: (_) => _PasswordDialog(wrong: wrong),
      );
      if (password == null) return;
      if (!context.mounted) return;
    }
    try {
      final entered = password;
      final package = await withProgress(context, s.handoverOpening, () => openHandover(bytes, password: entered));
      // Only now: whether the package belongs to an installation that is here already is decided
      // by its key, which is part of the payload.
      final target = await handoverTarget(package);
      var asNew = false;
      if (target.installation case final existing? when target.asks) {
        // Never replaced without asking: what changes, what stays, or set it up next to it.
        final changes = await handoverChanges(package, existing);
        if (!context.mounted) return;
        final choice = await showAdaptiveDialog<HandoverChoice>(
          context: context,
          builder: (_) => HandoverUpdateDialog(
            installation: existing.name,
            company: company,
            changes: changes,
            canSetUpNew: installations.switchable,
          ),
        );
        if (choice == null) return;
        asNew = choice == HandoverChoice.setUpNew;
      }
      // Tier limit as when creating an installation.
      if ((asNew || target.installation == null) && installations.list.length >= Plan.instance.maxInstallations) {
        if (!context.mounted) return;
        final plan = Plan.instance;
        if (plan.installationsCapped) return say(s.planOneInstallationHere, HorizontStatus.warning);
        await showPlanScreen(
          context,
          reason: s.planMoreInstallations(tierName(plan.value), plan.maxInstallations),
          need: plan.value == Tier.free ? Tier.plus : Tier.pro,
        );
        if (installations.list.length >= plan.maxInstallations) return;
      }
      if (!context.mounted) return;
      final installation = await withProgress(context, s.handoverOpening, () => applyHandover(package, asNew: asNew));
      return say(s.handoverImported(company, installation.name), HorizontStatus.positive);
    } on PackageException catch (e) {
      if (e.problem != PackageProblem.wrongPassword) return say(packageProblemText(e.problem), HorizontStatus.critical);
      wrong = true;
    } on Object catch (e) {
      debugPrint('Übergabepaket: $e');
      return say(s.packageCorrupt, HorizontStatus.critical);
    }
  }
}

/// Answer to "this package belongs to an installation that is here already".
enum HandoverChoice { update, setUpNew }

/// Asks before a package replaces the project of an installation: what changes (addresses,
/// devices, keys), that the customer's own data stays, and the way out as a new installation.
class HandoverUpdateDialog extends StatelessWidget {
  const HandoverUpdateDialog({
    super.key,
    required this.installation,
    required this.company,
    required this.changes,
    this.canSetUpNew = true,
  });

  final String installation;
  final String company;
  final HandoverChanges changes;

  /// Not in the add-on: it has one installation.
  final bool canSetUpNew;

  @override
  Widget build(BuildContext context) {
    final c = changes;
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: context.hz.textMuted);
    return AlertDialog.adaptive(
      title: Text(s.handoverUpdateTitle(installation)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: Gap.inner,
          children: [
            Text(s.handoverUpdateIntro(company)),
            // Who sends it and where the app connects afterwards: the two things a forged
            // package would change, so they stand out.
            if (c.companyBefore case final before?)
              HorizontNotice(HorizontStatus.warning, child: Text(s.handoverUpdateCompany(before, company))),
            if (c.gatewayAfter case final after?)
              HorizontNotice(
                HorizontStatus.warning,
                child: Text(
                  (c.gatewayBefore ?? '').isEmpty
                      ? s.handoverUpdateGatewayNew(after)
                      : s.handoverUpdateGateway(c.gatewayBefore!, after),
                ),
              ),
            if (c.groupsChanged) Text(s.handoverUpdateGroups(c.groupsAdded, c.groupsRemoved, c.groupsRenamed)),
            if (c.devicesChanged) Text(s.handoverUpdateDevices(c.devicesAdded, c.devicesRemoved, c.devicesRenamed)),
            if (!c.groupsChanged && !c.devicesChanged) Text(s.handoverUpdateNoChanges),
            if (c.packageHasKeys)
              Text(s.handoverUpdateKeysReplaced)
            else if (c.installationHasKeys != false)
              Text(s.handoverUpdateKeysRemoved),
            Text(s.handoverUpdateKeeps, style: muted),
          ],
        ),
      ),
      actions: [
        horizontDialogAction(context, label: s.commonCancel, onPressed: () => Navigator.pop(context)),
        if (canSetUpNew)
          horizontDialogAction(
            context,
            label: s.handoverUpdateAsNew,
            onPressed: () => Navigator.pop(context, HandoverChoice.setUpNew),
          ),
        horizontDialogAction(
          context,
          label: s.handoverUpdateConfirm,
          primary: true,
          onPressed: () => Navigator.pop(context, HandoverChoice.update),
        ),
      ],
    );
  }
}

Future<void> _receiveReport(BuildContext context, Uint8List bytes) async {
  final colors = context.hz;
  final messenger = ScaffoldMessenger.of(context);
  void say(String text, HorizontStatus status) =>
      messenger.showSnackBar(horizontMessageSnackBar(colors, text, status: status));
  final FaultReport report;
  try {
    report = FaultReport.fromFile(bytes);
  } on PackageException catch (e) {
    return say(packageProblemText(e.problem), HorizontStatus.critical);
  } on FormatException {
    return say(s.packageCorrupt, HorizontStatus.critical);
  }
  if (!await unlock(context, Feature.customerRecords) || !context.mounted) return;
  final installations = InstallationStore.instance;
  // The installation from the package; otherwise (other device) ask.
  // The key first: an id from another device may by chance be another installation's id here.
  var target = installations.byKey(report.key) ?? installations.byId(report.origin);
  if (target == null) {
    target = await showAdaptiveDialog<Installation>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: Text(s.faultPickInstallation(report.installationName)),
        children: [
          for (final i in installations.list)
            SimpleDialogOption(onPressed: () => Navigator.pop(dialog, i), child: Text(i.name)),
        ],
      ),
    );
    if (target == null || !context.mounted) return;
  }
  final installation = target;
  try {
    await withProgress(context, s.handoverOpening, () => receiveFaultReport(report, installation.id));
  } on Object catch (e) {
    debugPrint('Störungsmeldung: $e');
    return say(s.packageCorrupt, HorizontStatus.critical);
  }
  if (!context.mounted) return;
  say(s.faultReceived(installation.name), HorizontStatus.positive);
  await Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => CustomerDetailScreen(installation: installation)));
}

/// The electrician's own customer files from another own device: password, then the screen that
/// shows what would be added. Pro like the customer files themselves; nothing here is offered in
/// the customer's flows (a customer never gets such a file).
Future<void> _importCustomerFile(BuildContext context, Uint8List bytes) async {
  final colors = context.hz;
  final messenger = ScaffoldMessenger.of(context);
  void say(String text, HorizontStatus status) =>
      messenger.showSnackBar(horizontMessageSnackBar(colors, text, status: status));
  try {
    CustomerFile.readManifest(bytes);
  } on PackageException catch (e) {
    return say(packageProblemText(e.problem), HorizontStatus.critical);
  }
  if (!await unlock(context, Feature.customerRecords) || !context.mounted) return;
  var wrong = false;
  while (true) {
    if (!context.mounted) return;
    final password = await showAdaptiveDialog<String>(
      context: context,
      builder: (_) => _PasswordDialog(wrong: wrong),
    );
    if (password == null || !context.mounted) return;
    try {
      final (file, items) = await withProgress(context, s.customerImportOpening, () async {
        final file = await openCustomerFile(bytes, password: password);
        return (file, await planCustomerImport(file));
      });
      if (!context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => CustomerImportScreen(file: file, items: items),
        ),
      );
      return;
    } on PackageException catch (e) {
      if (e.problem != PackageProblem.wrongPassword) return say(packageProblemText(e.problem), HorizontStatus.critical);
      wrong = true;
    } on Object catch (e) {
      debugPrint('Kundenakten-Datei: $e');
      return say(s.packageCorrupt, HorizontStatus.critical);
    }
  }
}

/// "Set up by company X" with contact details, in the installation's card.
class HandoverOriginTile extends StatelessWidget {
  const HandoverOriginTile({super.key, required this.origin});

  final HandoverOrigin origin;

  Future<void> _launch(BuildContext context, Uri uri) async {
    final colors = context.hz;
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } on Object catch (e) {
      debugPrint('Link nicht geöffnet: $e');
    }
    messenger.showSnackBar(horizontMessageSnackBar(colors, s.customerLinkFailed, status: HorizontStatus.warning));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = origin.contact;
    final phone = phoneUri(c.phone);
    final mail = mailUri(c.email);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(s.handoverSetUpBy(c.name.isEmpty ? s.handoverUnknownCompany : c.name), style: theme.textTheme.titleSmall),
        if (c.address.isNotEmpty)
          Text(c.address, style: theme.textTheme.bodySmall?.copyWith(color: context.hz.textMuted)),
        Wrap(
          spacing: HzSpace.s8,
          children: [
            if (phone != null)
              TextButton.icon(
                onPressed: () => _launch(context, phone),
                icon: const Icon(AppIcons.phone, size: HzIconSize.row),
                label: Text(c.phone),
              ),
            if (mail != null)
              TextButton.icon(
                onPressed: () => _launch(context, mail),
                icon: const Icon(AppIcons.mail, size: HzIconSize.row),
                label: Text(c.email),
              ),
          ],
        ),
      ],
    );
  }
}

/// Last step of "An die Firma melden" (report to the company): describe, create
/// the file, send. Contains no keys and no account; works in every tier.
class FaultReportSendScreen extends StatefulWidget {
  const FaultReportSendScreen({
    super.key,
    required this.origin,
    required this.session,
    required this.since,
    this.tunnel,
    this.log,
  });

  final HandoverOrigin origin;
  final List<Telegram> session;
  final DateTime since;
  final KnxTunnel? tunnel;
  final TelegramLog? log;

  @override
  State<FaultReportSendScreen> createState() => _FaultReportSendScreenState();
}

class _FaultReportSendScreenState extends State<FaultReportSendScreen> {
  final _problem = TextEditingController();
  bool _busy = false;
  bool _sent = false;
  bool _keepNames = true;

  /// Nothing filters images: only on explicit request.
  bool _includeShots = false;

  int get _shotCount => {for (final a in AnnotationStore.instance.inRange(widget.since, null)) ...a.shots}.length;

  @override
  void dispose() {
    _problem.dispose();
    super.dispose();
  }

  Future<void> _send(BuildContext buttonContext) async {
    setState(() => _busy = true);
    try {
      final notes = AnnotationStore.instance.inRange(widget.since, null);
      final shots = <String, Uint8List>{};
      for (final id in _includeShots ? {for (final a in notes) ...a.shots} : const <String>{}) {
        if (await ShotStore.instance.read(id) case final jpeg?) shots[id] = jpeg;
      }
      final store = CatalogStore.instance;
      final report = buildFaultReport(
        origin: widget.origin,
        installationName: InstallationStore.instance.active.name,
        telegrams: widget.session,
        catalog: store.catalog,
        overrides: store.overrides,
        since: widget.since,
        problem: _problem.text,
        technical: await collectTechnical(tunnel: widget.tunnel, log: widget.log),
        log: appLogLines(),
        annotations: notes,
        shots: shots,
        secureAddresses: secureGroupAddresses(),
        keepNames: _keepNames,
        knownNames: knownPrivateNames(tunnel: widget.tunnel),
        includeShots: _includeShots,
      );
      final bytes = report.toFile();
      if (!mounted || !buttonContext.mounted) return;
      await _deliver(
        buttonContext,
        bytes,
        fileName(s.faultFilePrefix, faultReportExtension),
        origin: rectOf(buttonContext),
      );
      if (mounted) setState(() => _sent = true);
    } on Object catch (e) {
      debugPrint('Störungsmeldung: $e');
      if (mounted) showHorizontMessage(context, s.exportFailedGeneric, status: HorizontStatus.critical);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hz = context.hz;
    final company = widget.origin.contact.name.isEmpty ? s.handoverUnknownCompany : widget.origin.contact.name;
    return Scaffold(
      appBar: AppBar(title: Text(s.faultReportTo(company))),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: Widths.reading),
          child: ListView(
            padding: Gap.page,
            children: [
              Text(s.faultExplain(company), style: theme.textTheme.bodyMedium?.copyWith(color: hz.textMuted)),
              const SizedBox(height: Gap.section),
              HorizontField(
                label: s.faultProblem,
                child: TextField(
                  controller: _problem,
                  style: context.hzTheme.field,
                  minLines: 3,
                  maxLines: 8,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(hintText: s.faultProblemHint),
                ),
              ),
              const SizedBox(height: Gap.item),
              RowCard(
                children: [
                  SwitchRow(
                    title: s.diagNamesTitle,
                    meta: s.diagNamesHintEmpty,
                    value: _keepNames,
                    onChanged: (v) => setState(() => _keepNames = v),
                  ),
                  if (_shotCount > 0)
                    SwitchRow(
                      title: s.diagShotsTitle,
                      meta: _includeShots ? s.diagShotsHint : s.faultShotsLeftOut(_shotCount),
                      value: _includeShots,
                      onChanged: (v) => setState(() => _includeShots = v),
                    ),
                ],
              ),
              const SizedBox(height: Gap.section),
              const SizedBox(height: Gap.section),
              Builder(
                builder: (buttonContext) =>
                    FilledButton(onPressed: _busy ? null : () => _send(buttonContext), child: Text(s.faultSend)),
              ),
              if (_sent) ...[
                const SizedBox(height: Gap.section),
                Text(s.faultSentHint(company), style: theme.textTheme.bodyMedium),
              ],
              const SizedBox(height: Gap.section),
              Text(s.faultPrivacy, style: theme.textTheme.bodySmall?.copyWith(color: hz.textFaint)),
            ],
          ),
        ),
      ),
    );
  }
}
