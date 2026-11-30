/// Content of the illustrative agent architecture demo: the nine original
/// Command Center specialists and the eight stages with English and Tamil
/// narration. Nothing here reflects live status.
class DemoAgent {
  const DemoAgent(this.name, this.code, {this.side});
  final String name;
  final String code;

  /// 'bull' or 'bear' in the illustrative debate; null for agents that do not
  /// take a side in it.
  final String? side;
}

/// Verbatim names and codes from the original GreenSoil Command Center.
const demoAgents = <DemoAgent>[
  DemoAgent('AI Analyst Agent', 'ORACLE', side: 'bull'),
  DemoAgent('Indicator Agent', 'VECTOR', side: 'bull'),
  DemoAgent('Telegram Agent', 'RELAY'),
  DemoAgent('P&L Ledger Agent', 'LEDGER'),
  DemoAgent('Market Intelligence Agent', 'PULSE', side: 'bull'),
  DemoAgent('Trading Bot Agent', 'PILOT'),
  DemoAgent('Risk Management Agent', 'SENTINEL', side: 'bear'),
  DemoAgent('Data & Sync Agent', 'NEXUS', side: 'bear'),
  DemoAgent('Security Agent', 'AEGIS'),
];

class DemoStage {
  const DemoStage(this.title, this.titleTa, this.en, this.ta);
  final String title;
  final String titleTa;
  final String en;
  final String ta;
}

const demoStages = <DemoStage>[
  DemoStage('User request', 'பயனர் கோரிக்கை',
      'You give JARVIS a request by voice or text.',
      'நீங்கள் குரல் அல்லது எழுத்து மூலம் ஜார்விஸிடம் ஒரு கோரிக்கை தருகிறீர்கள்.'),
  DemoStage('CIC receives', 'மைய நுண்ணறிவு பெறுகிறது',
      'The Central Intelligence Core receives it and works out what is being asked.',
      'மைய நுண்ணறிவு மையம் அதைப் பெற்று, என்ன கேட்கப்படுகிறது என்பதைப் புரிந்துகொள்கிறது.'),
  DemoStage('Branching connections', 'கிளை இணைப்புகள்',
      'It opens connections to the specialists who can help.',
      'உதவக்கூடிய நிபுணர் ஏஜென்ட்களுடன் இணைப்புகளைத் திறக்கிறது.'),
  DemoStage('Specialist deployment', 'நிபுணர்கள் இணைகிறார்கள்',
      'Nine specialists join one by one: Analyst, Indicator, Telegram, Ledger, Market, Trading Bot, Risk, Data and Security.',
      'ஒன்பது நிபுணர்கள் ஒவ்வொருவராக இணைகிறார்கள்: அனலிஸ்ட், இண்டிகேட்டர், டெலிகிராம், லெட்ஜர், மார்க்கெட், டிரேடிங் பாட், ரிஸ்க், டேட்டா, செக்யூரிட்டி.'),
  DemoStage('Task routing', 'பணி பகிர்வு',
      'Each part of the task is routed to the specialist that owns it.',
      'பணியின் ஒவ்வொரு பகுதியும் அதற்குப் பொறுப்பான நிபுணருக்கு அனுப்பப்படுகிறது.'),
  DemoStage('Debate and rebuttal', 'விவாதமும் மறுப்பும்',
      'Specialists debate. Each side answers the other, dissent is kept on record, and Risk or Data can veto.',
      'நிபுணர்கள் விவாதிக்கிறார்கள். ஒவ்வொரு தரப்பும் மறுப்பு சொல்கிறது; மாறுபட்ட கருத்துகள் பதிவில் இருக்கும்; ரிஸ்க் அல்லது டேட்டா ஏஜென்ட் தடை செய்யலாம்.'),
  DemoStage('Neutral arbiter', 'நடுநிலை நடுவர்',
      'A neutral arbiter weighs the evidence and decides, without taking a side.',
      'நடுநிலையான நடுவர் எந்தப் பக்கமும் சாயாமல் ஆதாரங்களை எடைபோட்டு முடிவு செய்கிறார்.'),
  DemoStage('Output', 'முடிவு',
      'You get one answer, with the reasons and the dissent shown. This is an illustration, not live status.',
      'காரணங்களுடனும் மாறுபட்ட கருத்துகளுடனும் ஒரே பதில் உங்களுக்குக் கிடைக்கிறது. இது ஒரு விளக்கக் காட்சி மட்டுமே, நேரடி நிலை அல்ல.'),
];
