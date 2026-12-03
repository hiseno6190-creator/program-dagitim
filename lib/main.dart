import 'package:url_launcher/url_launcher.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:excel/excel.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter/services.dart';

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

  Map<String, dynamic> toJson() => {
        'name': name,
        'lessonCount': lessonCount,
      };

  factory TeacherInfo.fromJson(Map<String, dynamic> json) {
    return TeacherInfo(
      name: json['name'] as String,
      lessonCount: json['lessonCount'] as int,
    );
  }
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
  static const String teachersKey = 'saved_teachers';
  static const String fileNameKey = 'saved_file_name';
  static const String warningsKey = 'saved_warnings';
  static const String excelPathKey = 'saved_excel_path';
  static const String contactMappingsKey = 'teacher_contact_mappings';

  String? selectedFileName;
  String? savedExcelPath;

  List<TeacherInfo> teachers = [];
  Map<String, dynamic> contactMappings = {};
  List<String> warnings = [];

  bool isLoading = false;
  bool isRestoring = true;
  bool sourceFileAvailable = false;

  String? errorMessage;

  @override
  void initState() {
    super.initState();
    loadSavedData();
  }

  Future<void> loadSavedData() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      final savedTeachers = prefs.getString(teachersKey);
      final savedFileName = prefs.getString(fileNameKey);
      final savedWarnings = prefs.getStringList(warningsKey);
      final excelPath = prefs.getString(excelPathKey);
      final savedMappings = prefs.getString(contactMappingsKey);
Map<String, dynamic> loadedMappings = {};

if (savedMappings != null) {
  loadedMappings = Map<String, dynamic>.from(
    jsonDecode(savedMappings),
  );
}

      List<TeacherInfo> loadedTeachers = [];

      if (savedTeachers != null) {
        final decoded = jsonDecode(savedTeachers) as List;

        loadedTeachers = decoded
            .map(
              (item) => TeacherInfo.fromJson(
                Map<String, dynamic>.from(item),
              ),
            )
            .toList();
      }

      bool fileExists = false;

      if (excelPath != null) {
        fileExists = await File(excelPath).exists();
      }

      if (!mounted) return;

      setState(() {
        teachers = loadedTeachers;
        contactMappings = loadedMappings;
        selectedFileName = savedFileName;
        warnings = savedWarnings ?? [];
        savedExcelPath = excelPath;
        sourceFileAvailable = fileExists;
        isRestoring = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        isRestoring = false;
        errorMessage = 'Kayıtlı bilgiler yüklenemedi: $e';
      });
    }
  }

  Future<String> saveData(
    List<TeacherInfo> newTeachers,
    String fileName,
    List<String> newWarnings,
    List<int> excelBytes,
  ) async {
    final directory = await getApplicationDocumentsDirectory();

    final excelFile = File(
      '${directory.path}/ana_program.xlsx',
    );

    await excelFile.writeAsBytes(
      excelBytes,
      flush: true,
    );

    final prefs = await SharedPreferences.getInstance();

    final encodedTeachers = jsonEncode(
      newTeachers.map((teacher) => teacher.toJson()).toList(),
    );

    await prefs.setString(teachersKey, encodedTeachers);
    await prefs.setString(fileNameKey, fileName);
    await prefs.setStringList(warningsKey, newWarnings);
    await prefs.setString(excelPathKey, excelFile.path);
    return excelFile.path;
  }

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
        errorMessage = null;
      });

      final parsed = await Future<ExcelReadResult>.delayed(
        const Duration(milliseconds: 100),
        () => TimetableReader.parse(bytes),
      );

      if (parsed.teachers.isEmpty) {
        throw Exception(
          'Excel dosyasında öğretmen programı bulunamadı.',
        );
      }

      final savedPath = await saveData(
        parsed.teachers,
        file.name,
        parsed.warnings,
        bytes,
      );

      if (!mounted) return;

      setState(() {
        teachers = parsed.teachers;
        selectedFileName = file.name;
        savedExcelPath = savedPath;
        warnings = parsed.warnings;
        sourceFileAvailable = true;
        isLoading = false;
        errorMessage = null;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Öğretmen listesi ve ana Excel dosyası telefona kaydedildi.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      setState(() {
        isLoading = false;
        errorMessage = 'İşlem tamamlanamadı: $e';
      });
    }
  }

Future<void> shareTeacherProgram(TeacherInfo teacher) async {
  try {
    final mapping =
        contactMappings[teacher.name] as Map<String, dynamic>?;

    if (mapping == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Önce bu öğretmeni rehberden eşleştirin.'),
        ),
      );
      return;
    }

    String phone = (mapping['phone'] ?? '').toString();
    phone = phone.replaceAll(RegExp(r'[^0-9]'), '');

    if (phone.startsWith('0')) {
      phone = phone.substring(1);
    }

    if (phone.length == 10) {
      phone = '90$phone';
    }

    if (!phone.startsWith('90') || phone.length != 12) {
      throw Exception('Telefon numarası geçerli değil.');
    }

    if (savedExcelPath == null ||
        !await File(savedExcelPath!).exists()) {
      throw Exception('Ana Excel dosyası bulunamadı. Yeniden yükleyin.');
    }

    final originalBytes = await File(savedExcelPath!).readAsBytes();

    final outputBytes = TimetableReader.createTeacherWorkbook(
      originalBytes,
      teacher.name,
    );

    final directory = await getTemporaryDirectory();

    final safeName = teacher.name.replaceAll(
      RegExp(r'[\\/:*?"<>|]'),
      '_',
    );

    final outputFile = File(
      '${directory.path}/${safeName}_Ders_Programi.xlsx',
    );

    await outputFile.writeAsBytes(outputBytes, flush: true);

    const channel = MethodChannel('program_dagitim/whatsapp_share');

    await channel.invokeMethod<bool>(
      'shareTeacherFile',
      {
        'filePath': outputFile.path,
        'phone': phone,
        'text': 'Merhaba ${teacher.name}, ders programınız ektedir. Bilginize sunarım.',
      },
    );
  } catch (e) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Paylaşım hazırlanamadı: $e')),
    );
  }
}

  Future<void> openTeacherWhatsApp(TeacherInfo teacher) async {
  try {
    final mapping =
        contactMappings[teacher.name] as Map<String, dynamic>?;

    if (mapping == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Önce bu öğretmeni rehberden eşleştirin.'),
        ),
      );
      return;
    }

    String phone = (mapping['phone'] ?? '').toString();
    phone = phone.replaceAll(RegExp(r'[^0-9]'), '');

    if (phone.startsWith('0')) {
      phone = phone.substring(1);
    }

    if (phone.length == 10) {
      phone = '90$phone';
    }

    if (!phone.startsWith('90') || phone.length != 12) {
      throw Exception('Telefon numarası geçerli değil.');
    }

    if (savedExcelPath == null ||
        !await File(savedExcelPath!).exists()) {
      throw Exception('Ana Excel dosyası bulunamadı. Yeniden yükleyin.');
    }

    final originalBytes = await File(savedExcelPath!).readAsBytes();

    final outputBytes = TimetableReader.createTeacherWorkbook(
      originalBytes,
      teacher.name,
    );

    final directory = await getTemporaryDirectory();

    final safeName = teacher.name.replaceAll(
      RegExp(r'[\\/:*?"<>|]'),
      '_',
    );

    final outputFile = File(
      '${directory.path}/${safeName}_Ders_Programi.xlsx',
    );

    await outputFile.writeAsBytes(outputBytes, flush: true);

    const message =
        'Merhaba, yeni ders programınız ektedir.\n\n'
        'Karadağ Ortaokulu Ders Programı uygulamasını kullanıyorsanız '
        'lütfen bu Excel dosyasını açıp cihazınıza kaydedin. '
        'Ardından uygulamaya yükleyerek güncel ders programınızı '
        'kullanmaya başlayabilirsiniz.\n\n'
        'İyi çalışmalar dileriz.';

    const channel = MethodChannel('program_dagitim/whatsapp_share');

    await channel.invokeMethod<bool>(
      'shareTeacherFile',
      {
        'filePath': outputFile.path,
        'phone': phone,
        'text': message,
      },
    );
  } catch (e) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Paylaşım hazırlanamadı: $e')),
    );
  }
}
    Future<void> chooseContactForTeacher(TeacherInfo teacher) async {
    try {
      final permission =
    await FlutterContacts.permissions.request(PermissionType.read);

if (permission != PermissionStatus.granted) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text('Telefon rehberi izni verilmedi.'),
    ),
  );
  return;
}
      final Contact? picked =
          await FlutterContacts.native.showPicker(
        properties: {ContactProperty.phone},
      );

      if (picked == null) return;

      final phone = picked.phones.isNotEmpty
          ? picked.phones.first.number
          : '';

      if (phone.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Seçilen kişinin telefon numarası bulunamadı.'),
          ),
        );
        return;
      }

      final newMapping = {
        'contactId': picked.id,
        'displayName': picked.displayName,
        'phone': phone,
      };

      final updatedMappings = Map<String, dynamic>.from(contactMappings);
      updatedMappings[teacher.name] = newMapping;

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        contactMappingsKey,
        jsonEncode(updatedMappings),
      );

      if (!mounted) return;

      setState(() {
        contactMappings = updatedMappings;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${teacher.name} için ${picked.displayName} eşleştirildi.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Rehber açılamadı: $e'),
        ),
      );
    }
    }
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Program Dağıtım',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: false,
        backgroundColor: Colors.white,
      ),
      body: SafeArea(
        child: isRestoring
            ? const Center(
                child: CircularProgressIndicator(),
              )
            : ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [
                          Color(0xFF087EBC),
                          Color(0xFF35A9D6),
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.school_rounded,
                          color: Colors.white,
                          size: 38,
                        ),
                        SizedBox(height: 14),
                        Text(
                          'Öğretmen Programı Dağıtımı',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 21,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        SizedBox(height: 7),
                        Text(
                          'Okulun ana ders programını yükleyin. '
                          'Öğretmenlerin programlarını ayrı ayrı hazırlayalım.',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  Card(
                    color: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                      side: const BorderSide(
                        color: Color(0xFFE1EAF1),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '1. Ana Excel Programını Yükle',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Okulun bütün öğretmenlerini içeren .xlsx dosyasını seçin.',
                            style: TextStyle(color: Colors.black54),
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed:
                                  isLoading ? null : selectExcelFile,
                              icon: const Icon(Icons.upload_file),
                              label: const Text('Excel Dosyası Seç'),
                            ),
                          ),
                          if (selectedFileName != null) ...[
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                const Icon(
                                  Icons.description,
                                  color: Color(0xFF087EBC),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    selectedFileName!,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (teachers.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Icon(
                                  sourceFileAvailable
                                      ? Icons.verified
                                      : Icons.warning_amber_rounded,
                                  color: sourceFileAvailable
                                      ? Colors.green
                                      : Colors.orange,
                                  size: 18,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    sourceFileAvailable
                                        ? 'Öğretmen listesi ve ana Excel dosyası telefonda saklanıyor.'
                                        : 'Öğretmen listesi kayıtlı; ana Excel dosyası bulunamadı.',
                                    style: TextStyle(
                                      color: sourceFileAvailable
                                          ? Colors.green
                                          : Colors.orange,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (isLoading) ...[
                            const SizedBox(height: 18),
                            const LinearProgressIndicator(),
                            const SizedBox(height: 8),
                            const Text('Excel dosyası okunuyor...'),
                          ],
                          if (errorMessage != null) ...[
                            const SizedBox(height: 14),
                            Text(
                              errorMessage!,
                              style: const TextStyle(
                                color: Colors.red,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (teachers.isNotEmpty) ...[
                    const SizedBox(height: 22),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Bulunan Öğretmenler',
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFDDF3FF),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            '${teachers.length} öğretmen',
                            style: const TextStyle(
                              color: Color(0xFF087EBC),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ...teachers.asMap().entries.map((entry) {
                      final index = entry.key;
                      final teacher = entry.value;
                      final mapping = contactMappings[teacher.name] as Map<String, dynamic>?;

                      return Card(
                        color: Colors.white,
                        elevation: 0,
                        margin: const EdgeInsets.only(bottom: 8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                          side: const BorderSide(
                            color: Color(0xFFE1EAF1),
                          ),
                        ),
                        child: ListTile(
                          onTap: isLoading
    ? null
    : () => shareTeacherProgram(teacher),
                          leading: CircleAvatar(
                            backgroundColor: const Color(0xFFDDF3FF),
                            child: Text(
                              '${index + 1}',
                              style: const TextStyle(
                                color: Color(0xFF087EBC),
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          subtitle: mapping == null
    ? const Text('Telefon rehberi eşleştirilmedi')
    : Text('${mapping['displayName']} • ${mapping['phone']}'),
                          title: Text(
                            teacher.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          trailing: Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    Text(
      '${teacher.lessonCount} ders',
      style: const TextStyle(
        color: Color(0xFF087EBC),
        fontWeight: FontWeight.bold,
      ),
    ),
    IconButton(
      icon: const Icon(
        Icons.contact_phone_outlined,
        color: Color(0xFF087EBC),
      ),
      tooltip: 'Rehberden kişi seç',
      onPressed: isLoading
          ? null
          : () => chooseContactForTeacher(teacher),
    ),
        IconButton(
      icon: const Icon(
        Icons.chat_outlined,
        color: Colors.green,
      ),
      tooltip: 'WhatsApp sohbetini aç',
      onPressed: isLoading
          ? null
          : () => openTeacherWhatsApp(teacher),
    ),
  ],
),
                        ),
                      );
                    }),
                  ],
                  if (warnings.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      '${warnings.length} uyarı bulundu.',
                      style: const TextStyle(color: Colors.orange),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}

class TimetableReader {
    static List<int> createTeacherWorkbook(
    List<int> bytes,
    String teacherName,
  ) {
    final sourceWorkbook = Excel.decodeBytes(bytes);
    final wantedName = normalize(teacherName);

    List<List<Data?>>? selectedRows;

    for (final sheetName in sourceWorkbook.tables.keys) {
      final sheet = sourceWorkbook.tables[sheetName];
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

        if (normalize(name) == wantedName) {
          selectedRows = rows.sublist(start, end);
          break;
        }
      }

      if (selectedRows != null) break;
    }

    if (selectedRows == null || selectedRows.isEmpty) {
      throw Exception('Öğretmenin programı bulunamadı.');
    }

    final outputWorkbook = Excel.createExcel();
    outputWorkbook.rename('Sheet1', 'Ders Programı');
    final outputSheet = outputWorkbook['Ders Programı'];

    for (int r = 0; r < selectedRows.length; r++) {
      for (int c = 0; c < selectedRows[r].length; c++) {
        final cell = selectedRows[r][c];

        if (cell == null || cell.value == null) continue;

        outputSheet
            .cell(CellIndex.indexByColumnRow(
              columnIndex: c,
              rowIndex: r,
            ))
            .value = cell.value;
      }
    }

    final result = outputWorkbook.encode();

    if (result == null || result.isEmpty) {
      throw Exception('Excel dosyası oluşturulamadı.');
    }

    return result;
    }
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

        if (seenNames.contains(normalizedName)) continue;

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
    final expectedRow = start + 5;

    if (expectedRow < end && expectedRow < rows.length) {
      final row = rows[expectedRow];
      if (row.length > 2) {
        final value = cellText(row[2]);
        if (isPlausibleName(value)) return value;
      }
    }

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

        if (lines.length >= 2) count++;
      }
    }

    return count;
  }
}
