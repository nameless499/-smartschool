import 'package:flutter_test/flutter_test.dart';
import 'package:smartschool/models/document_request.dart';
import 'package:smartschool/models/document_type.dart';
import 'package:smartschool/services/chat_assistant.dart';

DocumentType doc(
  String id,
  String name,
  double base,
  double extra,
  String availableTo, {
  List<String> needs = const [],
}) => DocumentType.fromJson({
  'id': id,
  'name': name,
  'base_price': base,
  'additional_copy_price': extra,
  'available_to': availableTo,
  'required_documents': needs,
});

final types = [
  doc('coe', 'Certificate of Enrollment', 80, 50, 'Student'),
  doc('cog', 'Certificate of Graduation', 150, 50, 'Alumni'),
  doc('dip', 'Diploma', 350, 100, 'Alumni', needs: ['Valid Student ID']),
  doc('hd', 'Honorable Dismissal', 80, 50, 'Student,Former'),
  doc('gm', 'Certification - Good Moral', 80, 80, 'All'),
  doc('tor_emp', 'Transcript of Records - Employment', 600, 600, 'Alumni'),
  doc('tor_eval', 'Transcript of Records - Evaluation', 1350, 1350, 'All'),
  doc('tor_prc1', 'Transcript of Records - PRC (First Request)', 0, 600, 'Alumni'),
];

DocumentRequest request(String id, String status, String payment) =>
    DocumentRequest.fromJson({
      'id': id,
      'request_number': 'REQ-202612-$id',
      'document_name': 'Diploma',
      'status': status,
      'payment_status': payment,
      'total_amount': 350,
    });

ChatAssistant assistantFor(
  String? category, {
  List<DocumentRequest> requests = const [],
}) => ChatAssistant(
  student: ChatStudent(
    fullName: 'Test Student',
    category: category,
    course: 'BSIT',
    yearLevel: '3rd Year',
    yearGraduated: '2024',
    status: 'Transferred Out',
  ),
  types: types,
  requests: requests,
);

List<String> actions(ChatOutcome o) =>
    o.reply!.chips.map((c) => c.action).toList();

void main() {
  test('extra copies are charged at the extra-copy price', () {
    final diploma = types.firstWhere((t) => t.id == 'dip');
    expect(diploma.priceFor(1), 350);
    expect(diploma.priceFor(3), 550);
    expect(types.firstWhere((t) => t.id == 'tor_prc1').priceFor(3), 1200);
  });

  test('a current student asking for a diploma is told why and offered '
      'something they can request', () {
    final o = assistantFor('Student').reply('Can I get my diploma?');
    expect(o.reply!.tone, ChatTone.warn);
    expect(o.reply!.title, "Diploma isn't available for current students");
    expect(actions(o), contains('req:coe'));
  });

  test('former students are offered another transcript instead of a blocked one', () {
    final a = assistantFor('Former');
    final o = a.reply('I need my TOR for employment');
    expect(o.reply!.title, contains("isn't available for former students"));
    expect(actions(o), contains('req:tor_eval'));
  });

  test('a vague TOR question lists only the transcripts the student can get',
      () {
    final o = assistantFor('Alumni').reply('I need my TOR');
    expect(actions(o), ['req:tor_emp', 'req:tor_eval', 'req:tor_prc1']);
  });

  test('a request is filed step by step in the chat', () {
    final a = assistantFor('Alumni');
    expect(a.reply('I need a diploma').reply!.title, contains('What is the'));
    expect(a.reply('For employment abroad').reply!.title, 'How many copies?');
    final confirm = a.reply('3 copies').reply!;
    expect(confirm.rows.last.value, '₱550.00');
    final submit = a.act('submit');
    expect(submit.effect, ChatEffect.submitRequest);
    expect(submit.draft!.purpose, 'For employment abroad');
    expect(submit.draft!.copies, 3);
  });

  test('clear questions are answered in the middle of a request', () {
    final a = assistantFor('Alumni', requests: [request('1', 'Pending', 'Unpaid')]);
    a.reply('I need a diploma');
    final track = a.reply('Where is my request?');
    expect(track.reply!.title, 'Your request');
    expect(actions(track), contains('paynow:1'));
    expect(actions(track), contains('resume'));
    expect(a.act('resume').reply!.title, contains('What is the Diploma for'));
  });

  test('other questions go to the AI with the student records', () {
    final a = assistantFor('Student');
    final o = a.reply('What time does the office open?');
    expect(o.effect, ChatEffect.askAi);
    expect(a.aiContext(), contains('Student type: Current Student'));
    expect(a.aiContext(), isNot(contains('Diploma')));
  });

  test('an account without a student record cannot request restricted '
      'documents', () {
    final o = assistantFor(null).reply('I need a diploma');
    expect(o.reply!.title, contains('needs a linked student record'));
  });
}
