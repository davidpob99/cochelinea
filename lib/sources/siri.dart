// What the app and tool/build_siri.dart share to talk to the SIRI services (SOAP) of some
// operators' apps, which are not documented. Without Flutter, so that the tool can use it.

/// The service of an operator. worker/ builds the same requests.
class SiriService {
  final String url, account, key;

  /// Name given to the service for the requests, if any.
  final String? requestor;

  /// The user agent to send, for the services that only answer some of them.
  final String? userAgent;

  /// Direction in the timetable of the variants (line, DirectionRef) that do not follow
  /// [direction]'s rule.
  final Map<(String, String), String> directions;

  const SiriService({
    required this.url,
    required this.account,
    required this.key,
    this.requestor,
    this.userAgent,
    this.directions = const {},
  });

  /// Direction in the timetable of a variant of a line: they are numbered 11, 31, 51... outward
  /// and 22, 42, 62... on the way back. Null if [ref] is not a number.
  String? direction(String line, String ref) {
    final number = int.tryParse(ref);
    return number == null ? null : directions[(line, ref)] ?? (number.isOdd ? '0' : '1');
  }

  Map<String, String> headers(String operation) => {
    'User-Agent': ?userAgent,
    'Content-Type': 'text/xml; charset=utf-8',
    'SOAPAction': '"http://tempuri.org/$operation"',
  };

  String get credentials =>
      '<s:AccountId>$account</s:AccountId><s:AccountKey>$key</s:AccountKey>'
      '${requestor == null ? '' : '<s:RequestorRef>$requestor</s:RequestorRef>'}';

  /// The SOAP body of a request with [content]. The wrappers must be unqualified (xmlns=""): left
  /// in the tempuri namespace, the service answers "Empty request".
  String request(String operation, String content) {
    final now = '<s:RequestTimestamp>${DateTime.now().toUtc().toIso8601String()}</s:RequestTimestamp>';
    return '<?xml version="1.0" encoding="UTF-8"?>'
        '<soap:Envelope xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/"><soap:Body>'
        '<$operation xmlns="http://tempuri.org/"><request>'
        '<ServiceRequestInfo xmlns="" xmlns:s="http://www.siri.org.uk/siri">$now$credentials</ServiceRequestInfo>'
        '<Request xmlns="" xmlns:s="http://www.siri.org.uk/siri" version="2.0">$now$content</Request>'
        '</request></$operation></soap:Body></soap:Envelope>';
  }
}

const siriServices = {
  // palbus.es has a WAF that only lets its app's user agent through.
  'palencia': SiriService(
    url: 'https://www.palbus.es/Siri/SiriWS.asmx',
    account: 'siripalbus',
    key: 'siri1palbus*',
    requestor: 'cochelinea',
    userAgent: 'ksoap2-android/2.6.0+',
  ),
  'avila': SiriService(
    url: 'https://sirigmv.avanzagrupo.com/Siriv2_Avilabus/SiriWS.asmx',
    account: 'avilabus',
    key: 'avilabus',
    directions: {('4', '23'): '1'},
  ),
  'soria': SiriService(
    url: 'https://sirigmv.avanzagrupo.com/Siriv2/SiriWS.asmx',
    account: 'soria',
    key: 'soria',
    // Its lines are circular. C does its circle in three trips, one after the other.
    directions: {('C', '21'): '1', ('C', '31'): '2'},
  ),
  'segovia': SiriService(
    url: 'https://sirigmv.avanzagrupo.com/Siriv2/SiriWS.asmx',
    account: 'SegoviaGeo',
    key: 'SegoviaGeo',
    directions: {('4', '82'): '0'},
  ),
};

/// Content of each [tag] element, which cannot have another one inside.
Iterable<String> siriAll(String xml, String tag) =>
    RegExp('<$tag(?: [^>]*)?>(.*?)</$tag>', dotAll: true).allMatches(xml).map((m) => m[1]!);

/// Text of the first [tag] element, null if there is none.
String? siriText(String xml, String tag) => _text(siriAll(xml, tag).firstOrNull);

/// Name in a [tag] element that can be repeated in several languages. The one in Spanish is the
/// full one: without a language, Ávila's are cut to ten letters.
String? siriName(String xml, String tag) {
  final spanish = _text(RegExp('<$tag xml:lang="es-ES">(.*?)</$tag>', dotAll: true).firstMatch(xml)?[1]);
  return spanish == null || spanish.isEmpty ? siriText(xml, tag) : spanish;
}

String? _text(String? xml) => xml
    ?.trim()
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');
