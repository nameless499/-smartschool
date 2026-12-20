import 'package:flutter_test/flutter_test.dart';
import 'package:smartschool/models/document_request.dart';
import 'package:smartschool/models/document_type.dart';
import 'package:smartschool/services/chat_assistant.dart';
import 'package:smartschool/services/chatbot_service.dart';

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

/// The active documents: only those that work as an e-copy.
final types = [
  doc('coe', 'Certificate of Enrollment', 80, 50, 'Student'),
  doc('cog', 'Certificate of Graduation', 150, 50, 'Alumni',
      needs: ['Valid Student ID']),
  doc('gm', 'Certification - Good Moral', 80, 80, 'All'),
  doc('rec', 'Certificate of Recognition', 100, 50, 'All'),
  doc('tor_emp', 'Transcript of Records - Employment', 600, 600, 'Alumni'),
];

DocumentRequest request(String id, String status, String payment) =>
    DocumentRequest.fromJson({
      'id': id,
      'request_number': 'REQ-202612-$id',
      'document_name': 'Certificate of Graduation',
      'status': status,
      'payment_status': payment,
      'total_amount': 150,
    });

ChatAssistant assistantFor(
  String? category, {
  List<DocumentRequest> requests = const [],
  List<DocumentType>? docs,
}) => ChatAssistant(
  student: ChatStudent(
    fullName: 'Test Student',
    category: category,
    course: 'BSIT',
    yearLevel: '3rd Year',
    yearGraduated: '2024',
    status: 'Transferred Out',
  ),
  types: docs ?? types,
  requests: requests,
);

List<String> actions(ChatOutcome o) =>
    o.reply!.chips.map((c) => c.action).toList();

void main() {
  test('extra copies are charged at the extra-copy price', () {
    final cog = types.firstWhere((t) => t.id == 'cog');
    expect(cog.priceFor(1), 150);
    expect(cog.priceFor(3), 250);
    expect(types.firstWhere((t) => t.id == 'tor_emp').priceFor(3), 1800);
  });

  test('a current student asking for a graduate document is told why and '
      'offered something they can request', () {
    final o = assistantFor('Student').reply('Can I get my certificate of graduation?');
    expect(o.reply!.tone, ChatTone.warn);
    expect(
      o.reply!.title,
      "Certificate of Graduation isn't available for current students",
    );
    expect(actions(o), contains('req:coe'));
  });

  test('sealed and original documents are sent to the Registrar\'s Office', () {
    final a = assistantFor('Alumni');
    for (final ask in [
      'Can I get my diploma?',
      'I need a TOR for evaluation',
      'I need my transcript for the PRC board exam',
      'honorable dismissal please',
      'form 137',
    ]) {
      final o = a.reply(ask);
      expect(o.effect, ChatEffect.none, reason: ask);
      expect(o.reply!.title, contains("Registrar's Office"), reason: ask);
      expect(a.draft, isNull, reason: ask);
    }
    expect(a.aiContext(), contains('- The Diploma'));
  });

  test('a document switched back on is requestable again', () {
    final a = assistantFor('Alumni', docs: [
      ...types,
      doc('dip', 'Diploma', 350, 100, 'Alumni'),
    ]);
    expect(a.reply('I need a diploma').reply!.title, contains('What is the'));
    expect(a.aiContext(), isNot(contains('- The Diploma')));
  });

  test('the only TOR is for employment, and only alumni get it', () {
    final alumni = assistantFor('Alumni').reply('I need my TOR');
    expect(
      alumni.reply!.title,
      'Sure! What is the Transcript of Records - Employment for?',
    );
    expect(actions(alumni), contains('purpose:Employment abroad'));

    final former = assistantFor('Former').reply('I need my TOR');
    expect(former.reply!.title, contains("isn't available for former students"));
    expect(actions(former), contains('req:gm'));
    expect(former.reply!.lines.join(' '), contains('sealed TOR'));
  });

  test('a request is filed step by step in the chat', () {
    final a = assistantFor('Alumni');
    expect(
      a.reply('I need a certificate of graduation').reply!.title,
      contains('What is the'),
    );
    expect(a.reply('For employment abroad').reply!.title, 'How many copies?');
    final confirm = a.reply('3 copies').reply!;
    expect(confirm.rows.last.value, '₱250.00');
    final submit = a.act('submit');
    expect(submit.effect, ChatEffect.submitRequest);
    expect(submit.draft!.purpose, 'For employment abroad');
    expect(submit.draft!.copies, 3);
  });

  test('clear questions are answered in the middle of a request', () {
    final a = assistantFor('Alumni', requests: [request('1', 'Pending', 'Unpaid')]);
    a.reply('I need a certificate of graduation');
    final track = a.reply('Where is my request?');
    expect(track.reply!.title, 'Your request');
    expect(actions(track), contains('paynow:1'));
    expect(actions(track), contains('resume'));
    expect(
      a.act('resume').reply!.title,
      contains('What is the Certificate of Graduation for'),
    );
  });

  test('other questions go to the AI with the student records', () {
    final a = assistantFor('Student');
    final o = a.reply('What time does the office open?');
    expect(o.effect, ChatEffect.askAi);
    expect(a.aiContext(), contains('Student type: Current Student'));
    expect(a.aiContext(), isNot(contains('Certificate of Graduation')));
  });

  test('"what is" and its follow-ups explain the document', () {
    final a = assistantFor('Student', docs: [
      ...types,
      doc('moi', 'Certificate of Medium of Instruction', 150, 50, 'All'),
    ]);
    final first = a.reply('what is Certificate of Medium of instruction');
    expect(first.reply!.toMarkdown(), contains('language used to teach'));
    expect(first.reply!.toMarkdown(), contains('150.00'));

    for (final q in [
      'I mean what is the meaning',
      'what is it?',
      'What does it mean',
      'ano ibig sabihin nito',
    ]) {
      final o = a.reply(q);
      expect(o.effect, ChatEffect.none, reason: q);
      expect(o.reply!.toMarkdown(), contains('language used to teach'),
          reason: q);
    }

    // Another subject is not answered with the document's meaning.
    expect(a.reply('what is the meaning of scholarship').effect,
        ChatEffect.askAi);
    // With nothing being talked about, the AI gets it.
    expect(assistantFor('Student').reply('what is the meaning').effect,
        ChatEffect.askAi);
  });

  test('a meaning can be asked in the middle of a request', () {
    final a = assistantFor('Student')..act('req:gm');
    final o = a.reply('what does that mean');
    expect(o.reply!.toMarkdown(), contains('good behavior'));
    expect(actions(o), ['resume']);
    a.reply('For my scholarship');
    expect(a.draft!.purpose, 'For my scholarship');
  });

  test('documents the student cannot request here are still explained', () {
    final a = assistantFor('Student');
    expect(a.reply('what is a diploma?').reply!.toMarkdown(),
        contains('completed your degree'));
    expect(a.reply('what is a certificate of graduation').reply!.toMarkdown(),
        contains('finished your course'));
    expect(a.reply('what is the meaning').reply!.toMarkdown(),
        contains('finished your course'));
  });

  test('the AI gets the conversation before the question', () {
    final p = ChatbotService.buildPrompt('how much is that', null, [], null,
        history: [
          (fromStudent: true, text: 'what is good moral'),
          (fromStudent: false, text: 'x' * 900),
        ]);
    expect(p, contains('Student: what is good moral'));
    expect(p, contains('${'x' * 400}...'));
    expect(p, isNot(contains('x' * 401)));
    expect(ChatbotService.buildPrompt('hi', null, [], null),
        isNot(contains('Conversation so far:')));
  });

  test('an account without a student record cannot request restricted '
      'documents', () {
    final o = assistantFor(null).reply('I need a certificate of graduation');
    expect(o.reply!.title, contains('needs a linked student record'));
  });
}
