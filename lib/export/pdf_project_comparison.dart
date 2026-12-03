part of 'pdf_export.dart';

/// Label of a compared field, as the app and the PDF show it.
String projectFieldLabel(ProjectField f) => switch (f) {
  ProjectField.name => s.pcFieldName,
  ProjectField.path => s.pcFieldPath,
  ProjectField.dpt => s.pcFieldDpt,
  ProjectField.description => s.pcFieldDescription,
  ProjectField.links => s.pcFieldLinks,
  ProjectField.product => s.pcFieldProduct,
  ProjectField.manufacturer => s.pcFieldManufacturer,
  ProjectField.location => s.pcFieldLocation,
  ProjectField.serial => s.pcFieldSerial,
  ProjectField.medium => s.pcFieldMedium,
};

/// One changed field in words: "Name: Licht Küche → Licht Küche Decke".
String projectFieldChangeText(ProjectFieldChange c) {
  String value(String? v) => v == null ? s.pcEmpty : (c.field == ProjectField.dpt ? 'DPT $v' : v);
  // Same number of associations, other objects: an arrow between equal numbers says nothing.
  if (c.field == ProjectField.links && c.before == c.after) return s.pcLinksSame(int.tryParse(c.after ?? '') ?? 0);
  return '${projectFieldLabel(c.field)}: ${value(c.before)} → ${value(c.after)}';
}

/// Second line of an added or removed group address: group and data type, if known.
String? groupDiffDetail(GroupDiff d) {
  final g = d.entry;
  final parts = [if (g.path case final p? when p.trim().isNotEmpty) p, if (g.dpt case final t?) 'DPT $t'];
  return parts.isEmpty ? null : parts.join(metaSeparator);
}

/// Second line of an added or removed device: product and location, if known.
String? deviceDiffDetail(DeviceDiff d) {
  final x = d.entry;
  final parts = [
    for (final v in [x.product, x.location])
      if (v != null && v.trim().isNotEmpty) v,
  ];
  return parts.isEmpty ? null : parts.join(metaSeparator);
}

/// Label of a kind of difference.
String projectDiffKindLabel(ProjectDiffKind k) => switch (k) {
  ProjectDiffKind.added => s.pcAdded,
  ProjectDiffKind.removed => s.pcRemoved,
  ProjectDiffKind.changed => s.pcChanged,
};

/// Project comparison for the customer: which states, the result in one sentence, the numbers, then
/// every difference grouped by group addresses and devices and by new, removed and changed.
Future<Uint8List> buildProjectComparisonPdf(
  ProjectComparison c, {
  required String before,
  required String after,
  String customer = '',
  String site = '',
  String? project,
}) async {
  final fonts = await PdfFonts.load();
  int count(ProjectDiffKind k) => c.groupCount(k) + c.deviceCount(k);

  List<pw.Widget> table<T>(
    String target,
    List<ProjectDiff<T>> diffs,
    ProjectDiffKind kind,
    String Function(int) address,
    String? Function(ProjectDiff<T>) detail,
  ) {
    final rows = diffs.where((d) => d.kind == kind).toList();
    if (rows.isEmpty) return const [];
    final color = switch (kind) {
      ProjectDiffKind.added => _positive,
      ProjectDiffKind.removed => _critical,
      ProjectDiffKind.changed => _info,
    };
    return pdfSection(
      '$target$metaSeparator${projectDiffKindLabel(kind)}',
      fonts,
      count: rows.length,
      pw.Table(
        columnWidths: const {0: pw.FixedColumnWidth(64), 1: pw.FlexColumnWidth(5)},
        children: [
          for (final (i, d) in rows.indexed)
            pw.TableRow(
              decoration: pdfRowDecoration(i),
              children: [
                pdfPad(
                  pw.Text(
                    address(d.address),
                    style: pdfStyle(PdfPt.data, font: fonts.data, color: color),
                  ),
                ),
                pdfPad(
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(d.name, style: pdfStyle(PdfPt.body)),
                      if (kind == ProjectDiffKind.changed)
                        for (final f in d.fields)
                          pw.Text(projectFieldChangeText(f), style: pdfStyle(PdfPt.small, color: pdfMuted))
                      else if (detail(d) case final text?)
                        pw.Text(text, style: pdfStyle(PdfPt.small, color: pdfMuted)),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  return pdfDocument(
    title: s.pcTitle,
    subtitle: customer.isEmpty ? null : customer,
    project: project,
    fonts: fonts,
    content: [
      pdfSummary([
        (s.acceptCustomer, customer.isEmpty ? '—' : customer, 2),
        (s.acceptSite, site.isEmpty ? '—' : site.replaceAll('\n', ', '), 3),
      ], fonts),
      pw.SizedBox(height: 8),
      pdfSummary([(s.pcBefore, before, 1), (s.pcAfter, after, 1)], fonts),
      pw.SizedBox(height: 12),
      pw.Text(s.pcPdfResult(c.total), style: pdfStyle(PdfPt.body, font: fonts.semibold)),
      pw.SizedBox(height: 12),
      if (!c.isEmpty) ...[
        pdfSummary([
          (s.pcGroups, formatInt(c.groups.length), 2),
          (s.pcDevices, formatInt(c.devices.length), 2),
          (s.pcAdded, formatInt(count(ProjectDiffKind.added)), 1),
          (s.pcRemoved, formatInt(count(ProjectDiffKind.removed)), 1),
          (s.pcChanged, formatInt(count(ProjectDiffKind.changed)), 1),
        ], fonts),
        pw.SizedBox(height: 16),
      ],
      for (final kind in ProjectDiffKind.values) ...table(s.pcGroups, c.groups, kind, formatGroup, groupDiffDetail),
      for (final kind in ProjectDiffKind.values)
        ...table(s.pcDevices, c.devices, kind, formatIndividual, deviceDiffDetail),
      pw.Text(s.pcPdfNote, style: pdfStyle(PdfPt.small, color: pdfMuted)),
    ],
  );
}
