
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:excel/excel.dart';

void main() {
  runApp(const ProgramDagitimApp());
}

class ProgramDagitimApp extends StatelessWidget {
  const ProgramDagitimApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Program Dağıtım',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF087EBC),
        ),
        scaffoldBackgroundColor: const Color(0xFFF3F7FB),
      ),
      home: const HomePage(),
    );
  }
}

class TeacherInfo {
  final String name;
  final int lessonCount;

  const TeacherInfo({
    required this.name,
    required this.lessonCount,
  });
}

class ExcelReadResult {
  final List<TeacherInfo> teachers;
  final List<String> warnings;

  const ExcelReadResult({
    required this.teachers,
    required this.warnings,
  });
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  String? selectedFileName;
  List<TeacherInfo> teachers = [];
  List<String> warnings = [];
  bool isLoading = false;
  String? errorMessage;

  Future<void> selectExcelFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx'],
        withData: true,
      );

      if (result == null || result.files.isEmpty) return;

      final file = result.files.first;
      final bytes = file.bytes;

      if (bytes == null || bytes.isEmpty) {
        setState(() {
          errorMessage = 'Dosya içeriği okunamadı.';
        });
        return;
      }

      setState(() {
        isLoading = true;
        selectedFileName = file.name;
        teachers = [];
        warnings = [];
        errorMessage = null;
      });

      final parsed = await Future<ExcelReadResult>.delayed(
        const Duration(milliseconds: 100),
        () => TimetableReader.parse(bytes),
      );

      if (!mounted) return;

      setState(() {
        teachers = parsed.teachers;
        warnings = parsed.warnings;
        isLoading = false;

        if (teachers.isEmpty) {
          errorMessage =
              'Excel dosyasında öğretmen programı bulunamadı. '
              'Dosyanın yapısını kontrol etmeliyiz.';
        }
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        isLoading = false;
        errorMessage = 'Excel dosyası okunamadı: $e';
      });
    }
  }
}

class TimetableReader {
  static const List<String> dayNames = [
    'pazartesi',
    'salı',
    'sali',
    'çarşamba',
    'carsamba',
    'perşembe',
    'persembe',
    'cuma',
  ];

  static String cellText(Data? cell) {
    if (cell == null || cell.value == null) return '';
    return cell.value.toString().trim();
  }

  static String normalize(String value) {
    return value
        .toLowerCase()
        .replaceAll('İ', 'i')
        .replaceAll('ı', 'i')
        .replaceAll('ş', 's')
        .replaceAll('ğ', 'g')
        .replaceAll('ü', 'u')
        .replaceAll('ö', 'o')
        .replaceAll('ç', 'c')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static bool isTeacherStart(List<Data?> row) {
    if (row.isEmpty) return false;
    final first = normalize(cellText(row[0]));
    return first == 't.c.' ||
        first == 't.c' ||
        first.startsWith('t.c.');
  }

  static bool isDay(String value) {
    final text = normalize(value);
    return dayNames.any((day) => text.startsWith(day));
  }

  static ExcelReadResult parse(List<int> bytes) {
    final workbook = Excel.decodeBytes(bytes);
    final teachers = <TeacherInfo>[];
    final warnings = <String>[];
    final seenNames = <String>{};

    for (final sheetName in workbook.tables.keys) {
      final sheet = workbook.tables[sheetName];
      if (sheet == null) continue;

      final rows = sheet.rows;
      final starts = <int>[];

      for (int i = 0; i < rows.length; i++) {
        if (isTeacherStart(rows[i])) {
          starts.add(i);
        }
      }

      for (int s = 0; s < starts.length; s++) {
        final start = starts[s];
        final end = s + 1 < starts.length
            ? starts[s + 1]
            : rows.length;

        final name = findTeacherName(rows, start, end);

        if (name.isEmpty) {
          warnings.add(
            '$sheetName sayfasında ${start + 1}. satırdaki öğretmen adı bulunamadı.',
          );
          continue;
        }

        final normalizedName = normalize(name);

        if (seenNames.contains(normalizedName)) {
          continue;
        }

        final lessonCount = countLessons(rows, start, end);

        teachers.add(
          TeacherInfo(
            name: name,
            lessonCount: lessonCount,
          ),
        );

        seenNames.add(normalizedName);
      }
    }

    teachers.sort(
      (a, b) => a.name.toLowerCase().compareTo(
            b.name.toLowerCase(),
          ),
    );

    return ExcelReadResult(
      teachers: teachers,
      warnings: warnings,
    );
  }

  static String findTeacherName(
    List<List<Data?>> rows,
    int start,
    int end,
  ) {
    // Bilinen Excel yapısında öğretmen adı başlangıç satırından
    // 5 satır sonra C sütununda bulunur.
    final expectedRow = start + 5;

    if (expectedRow < end && expectedRow < rows.length) {
      final row = rows[expectedRow];
      if (row.length > 2) {
        final value = cellText(row[2]);
        if (isPlausibleName(value)) return value;
      }
    }

    // Farklı yerleşimlerde adı C sütununda yakın satırlarda ara.
    for (int i = start + 1; i < end && i <= start + 8; i++) {
      if (i >= rows.length) break;
      final row = rows[i];

      if (row.length > 2) {
        final value = cellText(row[2]);
        if (isPlausibleName(value)) return value;
      }
    }

    return '';
  }

  static bool isPlausibleName(String value) {
    if (value.isEmpty) return false;

    final normalized = normalize(value);

    if (normalized == 't.c.' ||
        normalized == 't.c' ||
        normalized.contains('ogretmen') ||
        normalized.contains('programi')) {
      return false;
    }

    if (RegExp(r'^\d+$').hasMatch(value)) return false;

    return value.length >= 4;
  }

  static int countLessons(
    List<List<Data?>> rows,
    int start,
    int end,
  ) {
    int count = 0;

    // Haftalık program günlerini bul.
    // Her günün B-H sütunları 1-7. dersleri temsil eder.
    for (int i = start; i < end && i < rows.length; i++) {
      final row = rows[i];
      if (row.isEmpty) continue;

      if (!isDay(cellText(row[0]))) continue;

      for (int col = 1; col <= 7 && col < row.length; col++) {
        final value = cellText(row[col]);

        if (value.isEmpty) continue;

        final lines = value
            .split(RegExp(r'[\r\n]+'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();

        if (lines.length >= 2) {
          count++;
        }
      }
    }

    return count;
  }
}
