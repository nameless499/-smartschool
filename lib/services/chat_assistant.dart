import '../models/document_request.dart';
import '../models/document_type.dart';

/// A button shown under the assistant's last message. [action] is what the
/// assistant does when it is tapped (see [ChatAssistant.act]).
class ChatChip {
  final String label;
  final String action;

  const ChatChip(this.label, this.action);
}

enum ChatTone { normal, ok, warn }

/// One assistant message: a short title, a few lines, optional label/value
/// rows and the buttons for the next step.
class BotReply {
  final String? title;
  final List<String> lines;
  final List<MapEntry<String, String>> rows;
  final ChatTone tone;
  final List<ChatChip> chips;

  const BotReply({
    this.title,
    this.lines = const [],
    this.rows = const [],
    this.tone = ChatTone.normal,
    this.chips = const [],
  });

  BotReply withChips(List<ChatChip> more) => BotReply(
    title: title,
    lines: lines,
    rows: rows,
    tone: tone,
    chips: [...chips, ...more],
  );

  /// The message as Markdown, which is what the chat shows and saves.
  String toMarkdown() {
    final parts = <String>[
      if (title != null && title!.isNotEmpty) '**$title**',
      if (rows.isNotEmpty)
        rows.map((r) => '- **${r.key}:** ${r.value}').join('\n'),
      ...lines,
    ];
    return parts.join('\n\n');
  }
}

/// Things the chat screen does for the assistant, because they need the
/// database or another window.
enum ChatEffect { none, askAi, submitRequest, pay, openRequests }

class ChatOutcome {
  final BotReply? reply;
  final ChatEffect effect;

  /// For [ChatEffect.pay]: the request to pay for.
  final String? requestId;

  /// For [ChatEffect.askAi]: the student's question.
  final String? question;

  /// For [ChatEffect.submitRequest]: what to file.
  final RequestDraft? draft;

  const ChatOutcome(
    this.reply, {
    this.effect = ChatEffect.none,
    this.requestId,
    this.question,
    this.draft,
  });
}

/// The signed-in student, as far as the assistant needs to know.
class ChatStudent {
  final String fullName;

  /// 'Student', 'Alumni', 'Former', or null when the account is not linked
  /// to a student record.
  final String? category;
  final String course;
  final String yearLevel;
  final String yearGraduated;

  /// The record's status, e.g. 'Transferred Out' or 'Dropped'.
  final String status;

  const ChatStudent({
    required this.fullName,
    this.category,
    this.course = '',
    this.yearLevel = '',
    this.yearGraduated = '',
    this.status = '',
  });

  /// Builds the student from `get_my_student_status`, falling back to the
  /// profile name.
  factory ChatStudent.fromStatus(Map<String, dynamic>? s, String profileName) {
    String text(String key) => (s?[key]?.toString() ?? '').trim();
    final name = text('full_name');
    return ChatStudent(
      fullName: name.isNotEmpty ? name : profileName,
      category: text('student_category').isEmpty
          ? null
          : text('student_category'),
      course: text('course'),
      yearLevel: text('year_level'),
      yearGraduated: text('year_graduated'),
      status: text('enrollment_status'),
    );
  }

  String get firstName {
    var name = fullName.trim();
    // "Reyes, Ana M." -> "Ana M."
    if (name.contains(',')) name = name.split(',')[1].trim();
    return name.isEmpty ? 'there' : name.split(RegExp(r'\s+')).first;
  }

  /// 'Current Student', 'Inactive Student', 'Alumni' or 'Former Student'.
  String get typeLabel => switch (category) {
    'Student' => 'Current Student',
    'Inactive' => 'Inactive Student',
    'Alumni' => 'Alumni',
    'Former' => 'Former Student',
    _ => 'Student',
  };

  String get groupLabel => switch (category) {
    'Student' => 'current students',
    'Inactive' => 'inactive students',
    'Alumni' => 'alumni',
    'Former' => 'former students',
    _ => 'your account',
  };
}

enum FlowStep { purpose, copies, confirm }

/// A request the assistant is filling in with the student.
class RequestDraft {
  final DocumentType type;
  FlowStep step = FlowStep.purpose;
  String? purpose;
  int copies = 1;

  RequestDraft(this.type);

  double get total => ChatAssistant.priceFor(type, copies);
}

/// The chatbot's own logic: it answers document, fee, payment and tracking
/// questions from the school's data, and files a request step by step.
/// Anything else is passed to the AI ([ChatEffect.askAi]).
///
/// It has no Flutter or database code, so it can be tested on its own.
class ChatAssistant {
  final ChatStudent student;
  List<DocumentType> types;
  List<DocumentRequest> requests;

  RequestDraft? draft;

  /// The document the chat is about, so "what does it mean?" has an answer.
  String? _topic;

  ChatAssistant({
    required this.student,
    required this.types,
    this.requests = const [],
  });

  /// Forgets the request in progress and the topic, for a new conversation.
  void startOver() {
    draft = null;
    _topic = null;
  }

  // ============================================================
  // WHAT EACH DOCUMENT IS
  // ============================================================

  static const Map<String, String> _meanings = {
    'Certificate of Enrollment':
        'It proves that you are currently enrolled. It is often asked for in scholarship, loan or job applications.',
    'Certificate of Graduation':
        'It proves that you finished your course and graduated. It is often asked for in job and board exam (PRC) applications.',
    'Certificate of Medium of Instruction':
        'It states the language used to teach your course, which is usually English. It is often asked for when you apply to study or work abroad.',
    'Certificate of Recognition':
        'It confirms an award or honor you received in school.',
    'Certification - Good Moral':
        'It states that you showed good behavior in school. It is often asked for when you transfer, or apply for a scholarship or job.',
    'Certification - RLE Summary':
        'RLE means Related Learning Experience: the hospital and community training in health courses such as Nursing. It lists the training you completed.',
    'Special Order':
        'It is a document from CHED that recognizes your graduation from your course. It is sometimes asked for in PRC applications.',
    'Transcript of Records - Employment':
        'It is the official list of the subjects you took, with your grades and units. This one is for job applications.',
    'Transcript of Records - Evaluation':
        'It is the official list of the subjects you took, with your grades and units.',
    'Diploma':
        'It is the official certificate that proves you completed your degree.',
    'Honorable Dismissal':
        'It shows that you left the school in good standing, so another school can accept you as a transferee.',
    'Form 137':
        'It is your permanent high school record, with your subjects and grades.',
    'Authentication (CAV)':
        'CAV means Certification, Authentication and Verification. It confirms that your school records are genuine, often for use abroad.',
    'Certified True Copy':
        'It is a copy the school stamps to certify that it is the same as the original.',
  };

  /// "What is ...", "what does ... mean", "ano ang ...".
  static final _whatIsRe = RegExp(
    r"\bwhat(\s+is|'s|s|\s+are|\s+does)\b|\bmean(s|ing)?\b|\bdefin|\bexplain\b|\bano\b|\bsabihin\b",
  );

  static const _askWords = {
    'mean', 'means', 'meaning', 'explain', 'define', 'definition', 'sabihin',
    'about', 'purpose', //
  };
  static const _questionWords = {'what', 'whats', "what's", 'ano', 'anong', 'saan'};
  static const _pointWords = {
    'it', 'its', 'that', 'this', 'yan', 'iyan', 'yun', 'iyon', 'ito', 'nito',
    'niyan', 'nyan', //
  };
  static const _fillerWords = {
    'i', 'is', 'are', 'does', 'do', 'the', 'of', 'for', 'used', 'use', 'a',
    'document', 'certificate', 'certification', 'ok', 'okay', 'but', 'so',
    'and', 'no', 'please', 'pls', 'plss', 'can', 'could', 'you', 'u', 'tell',
    'me', 'ang', 'ng', 'sa', 'ba', 'po', 'ibig', 'para', 'yung', //
  };

  /// Whether [text] asks what the document already being talked about is:
  /// "I mean what is the meaning", "what is it?", "ano ibig sabihin". Any
  /// word that could be another subject means it does not.
  static bool _asksAboutTopic(String text) {
    final words = text
        .replaceAll('\u2019', "'")
        .replaceAll(RegExp(r"[^a-z' ]"), ' ')
        .split(' ')
        .where((w) => w.isNotEmpty)
        .toSet();
    final known = words.every(
      (w) =>
          _askWords.contains(w) ||
          _questionWords.contains(w) ||
          _pointWords.contains(w) ||
          _fillerWords.contains(w),
    );
    return known &&
        (words.any(_askWords.contains) ||
            (words.any(_questionWords.contains) &&
                words.any(_pointWords.contains)));
  }

  /// What the document named [name] is, for a question about its meaning.
  BotReply? _meaningReply(String name) {
    final meaning = _meanings[name];
    if (meaning == null) return null;
    final t = typeByName(name);
    return BotReply(
      title: name,
      lines: [meaning],
      chips: draft != null
          ? _resume
          : [
              if (t != null && canRequest(t))
                ChatChip('Request it for me', 'req:${t.id}'),
              const ChatChip('Other documents', 'list'),
            ],
    );
  }

  // ============================================================
  // PRICES AND TEXT HELPERS
  // ============================================================

  /// First copy at the base price, each extra copy at the extra-copy price.
  /// The database charges the same.
  static double priceFor(DocumentType type, int copies) =>
      type.priceFor(copies);

  static String peso(double amount) {
    final fixed = amount.toStringAsFixed(2);
    final parts = fixed.split('.');
    final whole = parts[0].replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    return '₱$whole.${parts[1]}';
  }

  static String feeText(DocumentType t) => t.basePrice == 0
      ? (t.additionalCopyPrice == 0
            ? 'Free'
            : 'Free (${peso(t.additionalCopyPrice)} for each extra copy)')
      : '${peso(t.basePrice)} (${peso(t.additionalCopyPrice)} for each extra copy)';

  static String shortFee(DocumentType t) =>
      t.basePrice == 0 ? 'free' : peso(t.basePrice);

  /// "Transcript of Records - Employment" -> "TOR: Employment".
  static String shortName(DocumentType t) => shortLabel(t.name);

  static String shortLabel(String n) {
    if (n.startsWith('Transcript of Records - ')) {
      return 'TOR: ${n.substring('Transcript of Records - '.length)}';
    }
    return n;
  }

  bool canRequest(DocumentType t) => t.isAvailableFor(student.category);

  List<DocumentType> get available => types.where(canRequest).toList();

  DocumentType? typeById(String id) {
    for (final t in types) {
      if (t.id == id) return t;
    }
    return null;
  }

  DocumentType? typeByName(String name) {
    for (final t in types) {
      if (t.name.toLowerCase() == name.toLowerCase()) return t;
    }
    return null;
  }

  static bool _isOthers(DocumentType t) =>
      t.name.toLowerCase().endsWith('others');

  // ============================================================
  // STANDARD BUTTONS
  // ============================================================

  static const _list = ChatChip('What can I request?', 'list');
  static const _reqAny = ChatChip('Request a document for me', 'reqany');
  static const _track = ChatChip('Track my request', 'track');
  static const _pay = ChatChip('How do I pay?', 'pay');
  static const _cancel = ChatChip('Cancel', 'cancel');

  List<ChatChip> get _resume => draft == null
      ? const []
      : [ChatChip('Continue my ${shortName(draft!.type)} request', 'resume')];

  List<ChatChip> get menuChips => [..._resume, _list, _reqAny, _track, _pay];

  // ============================================================
  // WELCOME
  // ============================================================

  BotReply welcome() => BotReply(
    title: 'Hi ${student.firstName}!',
    lines: [
      student.category == null
          ? "I'm the SmartSchool Assistant. I can answer questions about documents, fees, payments and your requests."
          : "I'm the SmartSchool Assistant. You're signed in as **${student.typeLabel}**, so I'll only suggest documents you can request.",
    ],
    chips: [_list, _reqAny, _track, _pay],
  );

  // ============================================================
  // TYPED MESSAGES
  // ============================================================

  static final _cancelRe = RegExp(
    r'^(cancel|stop|never ?mind|forget it|no thanks?|wag na|huwag na)\b',
  );
  static final _greetRe = RegExp(
    r'^(hi|hello|hey|good (morning|afternoon|evening)|kumusta|musta)\b',
  );
  static final _trackRe = RegExp(
    r"\bwhere(\s+is|'s|\s+are)\b|\bstatus\b|\btrack|\bfollow ?up|\bnasaan|\bany updates?\b|\bmy requests?\b",
  );
  static final _payRe = RegExp(
    r'\bpay(ment|ing)?\b|\bgcash\b|\bmaya\b|\breceipt\b|\bbayad',
  );
  static final _listRe = RegExp(
    r'what (can|documents?|docs?)\b.*\b(request|get|available)|what can i (request|get)|available documents|list of documents|which documents|anong (documents?|pwede)|\ball documents\b',
  );
  static final _infoRe = RegExp(
    r'how much|\bfees?\b|\bprice|\bcost|magkano|requirement|\brequire|what do i need|need to bring|\bbring\b|how long|tell me about|\babout\b',
  );
  static final _wantRe = RegExp(
    r'\b(need|want|request|get|order|apply|avail|kailangan|gusto|kuha|pa ?request)\b',
  );
  static final _reqAnyRe = RegExp(
    r'request (a|some) documents?( for me)?|request (it|one) for me|make a request|file a request',
  );

  ChatOutcome reply(String input) {
    final text = input.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (text.isEmpty) return const ChatOutcome(null);

    if (_cancelRe.hasMatch(text)) return ChatOutcome(_cancelDraft());

    final docs = matchDocuments(text);
    final isQuestion = text.endsWith('?');

    // Clear questions are answered even in the middle of a request.
    if (_greetRe.hasMatch(text) && text.length < 30 && docs.isEmpty) {
      return ChatOutcome(_greeting());
    }
    if (_trackRe.hasMatch(text) && !_listRe.hasMatch(text)) {
      return ChatOutcome(trackReply());
    }
    if (_payRe.hasMatch(text)) return ChatOutcome(payReply());
    if (_listRe.hasMatch(text)) return ChatOutcome(listReply());
    if (_officeOnlyReply(text) case final office?) return ChatOutcome(office);
    if (docs.isEmpty && _asksAboutTopic(text)) {
      final topic = draft?.type.name ?? _topic;
      final meaning = topic == null ? null : _meaningReply(topic);
      if (meaning != null) return ChatOutcome(meaning);
    }

    // Next, the answer to the step of a request in progress.
    final d = draft;
    if (d != null && docs.isEmpty && !isQuestion) {
      if (d.step == FlowStep.purpose) return ChatOutcome(_setPurpose(input));
      if (d.step == FlowStep.copies) return ChatOutcome(_setCopies(text));
    }

    if (docs.isNotEmpty) {
      final wantsInfo = _infoRe.hasMatch(text);
      final wantsRequest = !wantsInfo && _wantRe.hasMatch(text);
      return ChatOutcome(
        _aboutDocuments(
          docs,
          request: wantsRequest,
          explain: _whatIsRe.hasMatch(text),
        ),
      );
    }

    if (_reqAnyRe.hasMatch(text)) return ChatOutcome(_pickDocument());

    if (d != null && d.step == FlowStep.confirm && !isQuestion) {
      return ChatOutcome(
        BotReply(
          lines: const ['Tap **Submit request** to send it, or Cancel.'],
          chips: _confirmChips,
        ),
      );
    }

    // The AI's answer may be about something else; it gets the recent
    // messages to follow the conversation.
    _topic = null;
    return ChatOutcome(null, effect: ChatEffect.askAi, question: input.trim());
  }

  /// The buttons shown after an AI answer.
  List<ChatChip> get afterAiChips => [..._resume, _list, _track];

  // ============================================================
  // BUTTONS
  // ============================================================

  ChatOutcome act(String action) {
    final i = action.indexOf(':');
    final verb = i < 0 ? action : action.substring(0, i);
    final arg = i < 0 ? '' : action.substring(i + 1);

    switch (verb) {
      case 'list':
        return ChatOutcome(listReply());
      case 'reqany':
        return ChatOutcome(_pickDocument());
      case 'track':
        return ChatOutcome(trackReply());
      case 'pay':
        return ChatOutcome(payReply());
      case 'cancel':
        return ChatOutcome(_cancelDraft());
      case 'doc':
        final t = typeById(arg);
        return ChatOutcome(t == null ? _missing() : _info(t));
      case 'req':
        final t = typeById(arg);
        return ChatOutcome(t == null ? _missing() : startRequest(t));
      case 'purpose':
        return ChatOutcome(_setPurpose(arg));
      case 'copies':
        return ChatOutcome(_setCopies(arg));
      case 'resume':
        return ChatOutcome(_resumeReply());
      case 'submit':
        final d = draft;
        if (d == null || d.step != FlowStep.confirm) {
          return ChatOutcome(_missing());
        }
        return ChatOutcome(null, effect: ChatEffect.submitRequest, draft: d);
      case 'paynow':
        return ChatOutcome(null, effect: ChatEffect.pay, requestId: arg);
      case 'open':
        return const ChatOutcome(null, effect: ChatEffect.openRequests);
    }
    return ChatOutcome(_missing());
  }

  BotReply _missing() => BotReply(
    lines: const ["Sorry, I can't do that right now. What would you like to do?"],
    chips: menuChips,
  );

  BotReply _greeting() => BotReply(
    title: 'Hi ${student.firstName}!',
    lines: const [
      'I can help you request documents, check fees and requirements, pay, and track your requests.',
    ],
    chips: menuChips,
  );

  // ============================================================
  // FINDING DOCUMENTS IN A MESSAGE
  // ============================================================

  static final List<(RegExp, List<String>)> _aliases = [
    (RegExp(r'\bdiplomas?\b'), ['Diploma']),
    (
      RegExp(r'\bcoe\b|enrol+ment cert|cert\w* of enrol+ment|proof of enrol+ment'),
      ['Certificate of Enrollment'],
    ),
    (
      RegExp(r'\bcog\b|graduation cert|cert\w* of graduat|proof of graduation'),
      ['Certificate of Graduation', 'Certification - Certificate of Graduate'],
    ),
    (RegExp(r'good moral'), ['Certification - Good Moral']),
    (
      RegExp(r'honou?rable dismissal|\bdismissal\b|transfer credential'),
      ['Honorable Dismissal', 'Certification - Honorable Dismissal'],
    ),
    (RegExp(r'form ?137|\bf137\b|\bsf ?10\b'), ['Form 137']),
    (
      RegExp(r'\bcav\b|authentication'),
      ['Authentication (CAV)', 'Certification - CAV'],
    ),
    (RegExp(r'special order'), ['Special Order']),
    (RegExp(r'true copy|\bctc\b'), ['Certified True Copy']),
    (
      RegExp(r'medium of instruction|\bmoi\b'),
      ['Certificate of Medium of Instruction'],
    ),
    (RegExp(r'recognition'), ['Certificate of Recognition']),
    (RegExp(r'\brle\b'), ['Certification - RLE Summary']),
    (RegExp(r'photocop|xerox'), ['Photocopy']),
  ];

  static final _torRe = RegExp(r'\btors?\b|transcript');

  /// Documents SmartSchool does not hand out, because the student can't use
  /// an e-copy of them: sealed papers only the receiving office may open,
  /// originals, and stamped copies. They are requested at the Registrar's
  /// Office. Each is (what the student typed, its document names, what to
  /// call it, why). The reply is only given while none of those names is
  /// an active document type, so switching one back on in the database
  /// makes it requestable in the chat again.
  static final List<(RegExp, List<String>, String, String)> _officeOnly = [
    (
      RegExp(r'(\btors?\b|transcript).*(evaluat|\beval\b|transfer|\bprc\b|board|seal)'
          r'|(evaluat|\beval\b|transfer|\bprc\b|board|seal).*(\btors?\b|transcript)'),
      [
        'Transcript of Records - Evaluation',
        'Transcript of Records - PRC (First Request)',
        'Transcript of Records - PRC (Second Request)',
      ],
      'A sealed Transcript of Records',
      'A TOR for evaluation, transfer or the board exam (PRC) is sealed, and only the receiving school or office may open it',
    ),
    (
      RegExp(r'\bdiplomas?\b'),
      ['Diploma'],
      'The Diploma',
      'Only the original Diploma counts',
    ),
    (
      RegExp(r'honou?rable dismissal|\bdismissal\b|transfer credential'),
      ['Honorable Dismissal', 'Certification - Honorable Dismissal'],
      'Honorable Dismissal',
      'It is sent sealed to your new school',
    ),
    (
      RegExp(r'form ?137|\bf137\b|\bsf ?10\b'),
      ['Form 137'],
      'Form 137',
      'It is sent sealed from school to school',
    ),
    (
      RegExp(r'\bcav\b|authentication'),
      ['Authentication (CAV)', 'Certification - CAV'],
      'Authentication (CAV)',
      'It is stamped on the paper document itself',
    ),
    (
      RegExp(r'true copy|\bctc\b'),
      ['Certified True Copy'],
      'A Certified True Copy',
      'It is stamped on paper',
    ),
    (
      RegExp(r'photocop|xerox'),
      ['Photocopy'],
      'A photocopy',
      'It is a paper copy',
    ),
  ];

  /// The reply for a message about a document handled only at the
  /// Registrar's Office, or null.
  BotReply? _officeOnlyReply(String text) {
    for (final (re, names, label, why) in _officeOnly) {
      if (re.hasMatch(text) && names.every((n) => typeByName(n) == null)) {
        _topic = names.first;
        final meaning = _meanings[names.first];
        return BotReply(
          title: "$label is handled at the Registrar's Office",
          lines: [
            if (meaning != null && _whatIsRe.hasMatch(text)) meaning,
            'SmartSchool only gives out e-copies you can open and use yourself. '
                "$why, so please request it in person at the Registrar's Office.",
          ],
          chips: [..._resume, _list],
        );
      }
    }
    return null;
  }

  /// The document types a message is about, most likely first.
  List<DocumentType> matchDocuments(String text) {
    final found = <DocumentType>[];
    void add(DocumentType? t) {
      if (t != null && !found.contains(t)) found.add(t);
    }

    if (_torRe.hasMatch(text)) {
      var tors = types
          .where((t) => t.name.startsWith('Transcript of Records'))
          .where((t) => !_isOthers(t) || text.contains('other'))
          .toList();
      final narrowed = tors.where((t) {
        final n = t.name.toLowerCase();
        if (RegExp(r'employ|\bwork\b|\bjob\b').hasMatch(text)) {
          return n.contains('employment');
        }
        if (RegExp(r'evaluat|\beval\b').hasMatch(text)) {
          return n.contains('evaluation');
        }
        if (RegExp(r'\bprc\b|board').hasMatch(text)) {
          if (text.contains('second') || text.contains('2nd')) {
            return n.contains('second');
          }
          if (text.contains('first') || text.contains('1st')) {
            return n.contains('first');
          }
          return n.contains('prc');
        }
        return true;
      }).toList();
      if (narrowed.isNotEmpty) tors = narrowed;
      tors.forEach(add);
    }

    for (final (re, names) in _aliases) {
      if (re.hasMatch(text)) {
        for (final n in names) {
          add(typeByName(n));
        }
      }
    }

    // Any other document whose full name is typed.
    for (final t in types) {
      final name = t.name.toLowerCase();
      final plain = name.replaceAll(RegExp(r'^certification - '), '');
      if (text.contains(name) || (plain.length > 6 && text.contains(plain))) {
        add(t);
      }
    }
    return found;
  }

  // ============================================================
  // DOCUMENT ANSWERS
  // ============================================================

  /// [explain] adds what the document is, when that was the question.
  BotReply _aboutDocuments(
    List<DocumentType> docs, {
    required bool request,
    bool explain = false,
  }) {
    final open = docs.where(canRequest).toList();
    if (open.isEmpty) return blocked(docs.first, explain: explain);
    if (open.length == 1) {
      return request ? startRequest(open.first) : _info(open.first);
    }
    final allTor = open.every((t) => t.name.startsWith('Transcript'));
    return BotReply(
      title: allTor ? 'Which transcript do you need?' : 'Which one do you need?',
      lines: [
        allTor
            ? 'There are a few kinds of Transcript of Records. These are the ones you can request:'
            : 'These are the ones you can request:',
      ],
      chips: [
        for (final t in open.take(6))
          ChatChip(
            '${shortName(t)} · ${shortFee(t)}',
            '${request ? 'req' : 'doc'}:${t.id}',
          ),
      ],
    );
  }

  BotReply _info(DocumentType t) {
    if (!canRequest(t)) return blocked(t);
    _topic = t.name;
    return BotReply(
      title: t.name,
      lines: [
        ?_meanings[t.name],
        [
          '- **Fee:** ${feeText(t)}',
          t.requiredDocuments.isEmpty
              ? '- **You\'ll need:** nothing to upload'
              : '- **You\'ll need:** ${t.requiredDocuments.join(', ')}',
          '- Available to you as ${student.typeLabel}.',
        ].join('\n'),
      ],
      chips: [
        ChatChip('Request it for me', 'req:${t.id}'),
        _pay,
        const ChatChip('Other documents', 'list'),
      ],
    );
  }

  /// Why [t] can't be requested, and what to request instead.
  BotReply blocked(DocumentType t, {bool explain = false}) {
    _topic = t.name;
    if (student.category == null) {
      return BotReply(
        tone: ChatTone.warn,
        title: '${t.name} needs a linked student record',
        lines: const [
          "Your account isn't linked to a student record yet, so I can't confirm you can request this. Please visit the Registrar's Office.",
        ],
        chips: [_list],
      );
    }

    final why = switch (student.category) {
      'Student' =>
        "You're still enrolled${student.course.isEmpty ? '' : ' (${[student.course, student.yearLevel].where((s) => s.isNotEmpty).join(', ')})'}, so this is only for ${audienceOf(t)}.",
      'Alumni' =>
        "You graduated${student.yearGraduated.isEmpty ? '' : ' in ${student.yearGraduated}'}, so this is only for ${audienceOf(t)}.",
      _ =>
        "Our records show you ${student.status.toLowerCase() == 'dropped' ? 'stopped attending' : 'transferred out'} without graduating, so this is only for ${audienceOf(t)}.",
    };

    final alt = alternativeFor(t);
    return BotReply(
      tone: ChatTone.warn,
      title: "${t.name} isn't available for ${student.groupLabel}",
      lines: [
        if (explain) ?_meanings[t.name],
        why,
        if (alt != null)
          'Instead, you can request **${alt.name}** (${shortFee(alt)}).',
        if (t.name.startsWith('Transcript of Records'))
          "If you need a sealed TOR (for evaluation or transfer), please request it at the Registrar's Office.",
        "If you think your record is wrong, please visit the Registrar's Office.",
      ],
      chips: [
        if (alt != null) ...[
          ChatChip('Request ${shortName(alt)} for me', 'req:${alt.id}'),
          ChatChip('Tell me about it', 'doc:${alt.id}'),
        ],
        _list,
      ],
    );
  }

  /// "alumni", "current students and former students", ...
  static String audienceOf(DocumentType t) {
    const names = {
      'Student': 'current students',
      'Inactive': 'inactive students',
      'Alumni': 'alumni',
      'Former': 'former students',
    };
    final groups = [
      for (final c in DocumentType.categories)
        if (t.audience.contains(c)) names[c]!,
    ];
    return groups.isEmpty ? 'some students' : groups.join(' and ');
  }

  static const Map<String, List<String>> _preferred = {
    'Student': [
      'Certificate of Enrollment',
      'Certification - Good Moral',
      'Certificate of Recognition',
    ],
    'Alumni': [
      'Certificate of Graduation',
      'Transcript of Records - Employment',
      'Certification - Good Moral',
    ],
    'Inactive': [
      'Certification - Good Moral',
      'Certificate of Recognition',
      'Certificate of Medium of Instruction',
    ],
    'Former': [
      'Certification - Good Moral',
      'Certificate of Recognition',
      'Certificate of Medium of Instruction',
    ],
  };

  /// A document this student *can* request instead of [t]: another of the
  /// same kind (e.g. another TOR) first, then the usual one for their group.
  DocumentType? alternativeFor(DocumentType t) {
    final family = t.name.split(' - ').first;
    for (final o in available) {
      if (o.id != t.id &&
          !_isOthers(o) &&
          t.name.contains(' - ') &&
          o.name.startsWith('$family - ')) {
        return o;
      }
    }
    for (final name in _preferred[student.category] ?? const <String>[]) {
      final o = typeByName(name);
      if (o != null && o.id != t.id && canRequest(o)) return o;
    }
    return null;
  }

  BotReply listReply() {
    final docs = available.where((t) => !_isOthers(t)).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    if (docs.isEmpty) {
      return BotReply(
        lines: const [
          "I couldn't find documents you can request right now. Please visit the Registrar's Office.",
        ],
        chips: [_track],
      );
    }
    final popular = [
      for (final name in _preferred[student.category] ?? const <String>[])
        if (typeByName(name) case final t? when canRequest(t)) t,
    ];
    return BotReply(
      title: student.category == null
          ? 'Documents you can request'
          : 'Documents you can request as ${student.typeLabel}',
      lines: [
        for (final g in DocumentType.grouped(docs))
          '**${g.key}**\n'
              '${g.value.map((t) => '- ${t.name}: ${shortFee(t)}').join('\n')}',
        'Fees shown are for the first copy.',
      ],
      chips: [
        ..._resume,
        for (final t in popular.take(3))
          ChatChip('Request ${shortName(t)}', 'req:${t.id}'),
        _reqAny,
      ],
    );
  }

  // ============================================================
  // REQUEST FLOW
  // ============================================================

  BotReply _pickDocument() {
    final popular = [
      for (final name in _preferred[student.category] ?? const <String>[])
        if (typeByName(name) case final t? when canRequest(t)) t,
    ];
    final others = available.where((t) => !_isOthers(t) && !popular.contains(t));
    return BotReply(
      title: 'Which document do you need?',
      lines: const ['Pick one, or type its name.'],
      chips: [
        for (final t in [...popular, ...others].take(6))
          ChatChip(shortName(t), 'req:${t.id}'),
        const ChatChip('See all documents', 'list'),
      ],
    );
  }

  List<String> _purposesFor(DocumentType t) =>
      t.name == 'Transcript of Records - Employment'
      ? const ['Local employment', 'Employment abroad']
      : _purposes;

  List<String> get _purposes => switch (student.category) {
    'Alumni' => const [
      'Employment',
      'Further studies',
      'Board exam (PRC)',
      'Personal copy',
    ],
    'Former' || 'Inactive' => const [
      'Transfer to another school',
      'Employment',
      'Personal copy',
    ],
    _ => const [
      'Scholarship',
      'School requirement',
      'Transfer to another school',
      'Personal copy',
    ],
  };

  BotReply startRequest(DocumentType t) {
    if (!canRequest(t)) return blocked(t);
    draft = RequestDraft(t);
    _topic = t.name;
    return _askPurpose(t);
  }

  BotReply _askPurpose(DocumentType t) => BotReply(
    title: 'Sure! What is the ${t.name} for?',
    lines: const ['Pick one, or type your own reason.'],
    chips: [for (final p in _purposesFor(t)) ChatChip(p, 'purpose:$p'), _cancel],
  );

  BotReply _askCopies(DocumentType t) => BotReply(
    title: 'How many copies?',
    lines: [
      t.basePrice == 0 && t.additionalCopyPrice == 0
          ? 'This document is free.'
          : 'First copy ${t.basePrice == 0 ? 'free' : peso(t.basePrice)}, each extra copy ${peso(t.additionalCopyPrice)}.',
    ],
    chips: [
      for (final n in [1, 2, 3]) ChatChip('$n', 'copies:$n'),
      _cancel,
    ],
  );

  static const _confirmChips = [
    ChatChip('Submit request', 'submit'),
    ChatChip('Cancel', 'cancel'),
  ];

  BotReply _confirm(RequestDraft d) => BotReply(
    title: 'Please check your request',
    rows: [
      MapEntry('Document', d.type.name),
      MapEntry('Purpose', d.purpose ?? ''),
      MapEntry('Copies', '${d.copies}'),
      MapEntry('Total fee', d.total == 0 ? 'Free' : peso(d.total)),
    ],
    lines: [
      if (d.type.requiredDocuments.isNotEmpty)
        "You'll also upload: ${d.type.requiredDocuments.join(', ')}.",
    ],
    chips: _confirmChips,
  );

  BotReply _setPurpose(String raw) {
    final d = draft;
    if (d == null) return _missing();
    final purpose = raw.trim();
    if (purpose.length < 5 ||
        purpose.length > 200 ||
        !RegExp(r'[a-zA-Z]').hasMatch(purpose)) {
      return BotReply(
        lines: const [
          'Please type a short reason (at least 5 letters), or pick one.',
        ],
        chips: [for (final p in _purposesFor(d.type)) ChatChip(p, 'purpose:$p'), _cancel],
      );
    }
    d.purpose = purpose;
    d.step = FlowStep.copies;
    return _askCopies(d.type);
  }

  BotReply _setCopies(String raw) {
    final d = draft;
    if (d == null) return _missing();
    final n = int.tryParse(RegExp(r'\d+').firstMatch(raw)?.group(0) ?? '');
    if (n == null || n < 1 || n > 50) {
      return BotReply(
        lines: const ['Please choose how many copies (1 to 50).'],
        chips: [
          for (final n in [1, 2, 3]) ChatChip('$n', 'copies:$n'),
          _cancel,
        ],
      );
    }
    d.copies = n;
    d.step = FlowStep.confirm;
    return _confirm(d);
  }

  BotReply _resumeReply() {
    final d = draft;
    if (d == null) return _missing();
    return switch (d.step) {
      FlowStep.purpose => _askPurpose(d.type),
      FlowStep.copies => _askCopies(d.type),
      FlowStep.confirm => _confirm(d),
    };
  }

  BotReply _cancelDraft() {
    final had = draft != null;
    draft = null;
    return BotReply(
      lines: [had ? 'Okay, I cancelled that. Anything else?' : 'Okay. Anything else?'],
      chips: menuChips,
    );
  }

  /// Shown after the request is saved.
  BotReply submitted(DocumentRequest r, DocumentType t) {
    draft = null;
    requests = [r, ...requests.where((x) => x.id != r.id)];
    return BotReply(
      tone: ChatTone.ok,
      title: 'Request submitted',
      rows: [
        MapEntry('Request no.', r.requestNumber),
        MapEntry('Document', '${r.documentName} × ${r.quantity}'),
        MapEntry('Total', r.totalAmount == 0 ? 'Free' : peso(r.totalAmount)),
        MapEntry('Status', '${r.status} · ${r.paymentStatus}'),
      ],
      lines: [
        if (r.totalAmount > 0)
          'Pay now, or pay later from My Requests. The Registrar starts once your payment is verified.',
        if (t.requiredDocuments.isNotEmpty)
          'Please upload your requirements in My Requests: ${t.requiredDocuments.join(', ')}.',
      ],
      chips: [
        if (r.totalAmount > 0) ChatChip('Pay now', 'paynow:${r.id}'),
        const ChatChip('Open My Requests', 'open'),
        _track,
      ],
    );
  }

  BotReply submitFailed(String message) => BotReply(
    tone: ChatTone.warn,
    title: 'Your request was not saved',
    lines: [message],
    chips: [const ChatChip('Try again', 'submit'), _cancel],
  );

  // ============================================================
  // TRACKING AND PAYING
  // ============================================================

  static bool isOpen(DocumentRequest r) => !const {
    'completed',
    'rejected',
    'cancelled',
  }.contains(r.status.toLowerCase());

  static bool needsPayment(DocumentRequest r) =>
      isOpen(r) &&
      r.totalAmount > 0 &&
      const {'unpaid', 'rejected'}.contains(r.paymentStatus.toLowerCase());

  DocumentRequest? get firstUnpaid {
    for (final r in requests) {
      if (needsPayment(r)) return r;
    }
    return null;
  }

  static String nextStep(DocumentRequest r) {
    final doc = r.documentName;
    final pay = r.paymentStatus.toLowerCase();
    final status = r.status.toLowerCase();
    if (status == 'ready for pickup') {
      return "Your $doc is ready. Bring a valid ID when you claim it at the Registrar's Office.";
    }
    if (pay == 'rejected') {
      return 'Your receipt for $doc was not accepted. Please pay again and upload a clear receipt.';
    }
    if (pay == 'unpaid' && r.totalAmount > 0) {
      return 'Pay for your $doc so the Registrar can start preparing it.';
    }
    if (pay == 'pending verification') {
      return 'The Registrar is checking your receipt for $doc.';
    }
    if (status == 'processing') {
      return "The Registrar is preparing your $doc. You'll get a notice when it's ready.";
    }
    return 'The Registrar will review your $doc request soon.';
  }

  BotReply trackReply() {
    if (requests.isEmpty) {
      return BotReply(
        title: 'No requests yet',
        lines: const ["You haven't requested any documents yet."],
        chips: [..._resume, _reqAny, _list],
      );
    }
    final open = requests.where(isOpen).toList();
    if (open.isEmpty) {
      final last = requests.first;
      return BotReply(
        title: 'All your requests are finished',
        rows: [
          MapEntry('${last.documentName} (${last.requestNumber})', last.status),
        ],
        chips: [..._resume, _reqAny, const ChatChip('Open My Requests', 'open')],
      );
    }
    final unpaid = firstUnpaid;
    return BotReply(
      title: open.length == 1 ? 'Your request' : 'Your open requests',
      rows: [
        for (final r in open.take(3))
          MapEntry(
            '${r.documentName} (${r.requestNumber})',
            '${r.status} · ${r.paymentStatus}',
          ),
      ],
      lines: [
        nextStep(open.first),
        if (open.length > 3) 'You have ${open.length - 3} more in My Requests.',
      ],
      chips: [
        if (unpaid != null)
          ChatChip('Pay for ${shortLabel(unpaid.documentName)}', 'paynow:${unpaid.id}'),
        const ChatChip('Open My Requests', 'open'),
        ..._resume,
        if (_resume.isEmpty) const ChatChip('Request another document', 'reqany'),
      ],
    );
  }

  BotReply payReply() {
    final unpaid = firstUnpaid;
    return BotReply(
      title: 'How to pay',
      lines: [
        [
          '- Open your request and tap **Pay**.',
          '- Scan the GCash or Maya QR code, then upload a screenshot of your receipt.',
          '- Not ready yet? Tap **Pay Later** and pay when you can.',
          '- The Registrar verifies the payment, then starts preparing your document.',
        ].join('\n'),
      ],
      chips: [
        if (unpaid != null)
          ChatChip('Pay for ${shortLabel(unpaid.documentName)}', 'paynow:${unpaid.id}'),
        ..._resume,
        _track,
        _list,
      ],
    );
  }

  BotReply payDone({required bool sent}) => BotReply(
    tone: sent ? ChatTone.ok : ChatTone.normal,
    title: sent ? 'Receipt sent' : null,
    lines: [
      sent
          ? "The Registrar will check your payment. You'll get a notice once it's verified."
          : 'No problem. You can pay later from My Requests.',
    ],
    chips: [..._resume, _track, _list],
  );

  // ============================================================
  // CONTEXT FOR THE AI
  // ============================================================

  /// Facts the AI may use for questions the assistant can't answer itself.
  String aiContext() {
    final lines = <String>[
      'Student type: ${student.typeLabel}'
          '${student.category == 'Alumni' && student.yearGraduated.isNotEmpty ? ' (graduated ${student.yearGraduated})' : ''}'
          '${student.category == 'Former' && student.status.isNotEmpty ? ' (${student.status})' : ''}',
      if (student.course.isNotEmpty) 'Course: ${student.course}',
      'Documents this student can request (first copy / each extra copy):',
      for (final t in available.where((t) => !_isOthers(t)))
        '- ${t.name}: ${peso(t.basePrice)} / ${peso(t.additionalCopyPrice)}.'
            '${_meanings[t.name] == null ? '' : ' ${_meanings[t.name]}'}',
      'SmartSchool only gives out e-copies. These are requested in person at '
          "the Registrar's Office, not in SmartSchool:",
      for (final (_, names, label, _) in _officeOnly)
        if (names.every((n) => typeByName(n) == null)) '- $label',
    ];
    final open = requests.where(isOpen).take(3).toList();
    if (open.isNotEmpty) {
      lines.add("The student's open requests:");
      for (final r in open) {
        lines.add(
          '- ${r.documentName} (${r.requestNumber}): ${r.status}, payment ${r.paymentStatus}',
        );
      }
    }
    return lines.join('\n');
  }
}
