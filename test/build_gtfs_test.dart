import 'package:flutter_test/flutter_test.dart';

import '../tool/build_gtfs.dart';
import 'gtfs_sample.dart';

void main() {
  final (:data, :shapes) = sampleGtfs();
  final schedule = data['schedule'] as Map;

  test('ids get the prefix; a route is a line and direction', () {
    expect([for (final l in data['lines']) l['id']], ['city:2']);
    expect([for (final r in data['routes']) r['id']], ['city:2-0']);
    expect(data['lines'][0]['text_color'], '000000');
    expect(data['stops'][0]['province_id'], '47');
  });

  test('quoted commas do not split a field', () => expect(data['stops'][0]['name'], 'Plaza Mayor, 1'));

  test('the commonest trip gives the stops; other stops are kept as variants', () {
    expect(data['route_stops']['city:2-0'], ['city:a', 'city:b', 'city:c']);
    expect(data['variant_stops']['city:2-0'], ['city:d']);
  });

  test('with longest, the trip with the most stops gives them', () {
    final tables = sampleTables();
    tables['stop_times']!.addAll(
      parseTable('trip_id,departure_time,stop_id,stop_sequence\nvariant,10:10:00,b,3\nvariant,10:20:00,c,4\n'),
    );
    final data = buildGtfs(tables, prefix: 'city', provinceOf: (_) => '47', longest: true).data;
    expect(data['route_stops']['city:2-0'], ['city:a', 'city:d', 'city:b', 'city:c']);
    expect(data['routes'][0]['headsign'], 'HOSPITAL');
  });

  test('stop codes are the public number', () {
    String? code(String raw) => buildGtfs(
      {...sampleTables(), 'stops': parseTable('stop_id,stop_code,stop_name,stop_lat,stop_lon\na,$raw,A,41.6,-4.7\n')},
      prefix: 'city',
      provinceOf: (_) => '47',
    ).data['stops'][0]['code'];
    expect([code('PA00402'), code('10'), code('0010'), code('A1B'), code('')], ['402', '10', '0010', 'A1B', null]);
  });

  test('trips with the same timing share a profile', () {
    expect(schedule['trips'], hasLength(4));
    expect(schedule['profiles'], hasLength(2));
  });

  test('a service day starts at noon minus 12 h, also on DST changes', () {
    final days = schedule['days'] as Map;
    expect(days['2027-01-11'], DateTime.utc(2027, 1, 10, 23).millisecondsSinceEpoch ~/ 1000);
    expect(days['2027-03-28'], DateTime.utc(2027, 3, 27, 22).millisecondsSinceEpoch ~/ 1000);
  });

  test('calendar.txt weekdays and exceptions are combined', () {
    final days = buildGtfs(
      {
        ...sampleTables(),
        'calendar': parseTable(
          'service_id,monday,tuesday,wednesday,thursday,friday,saturday,sunday,start_date,end_date\n'
          'W,1,1,0,0,0,0,0,20270104,20270112\n',
        ),
        'calendar_dates': parseTable('service_id,date,exception_type\nW,20270105,2\nW,20270106,1\n'),
      },
      prefix: 'city',
      provinceOf: (_) => '47',
    ).data['schedule']['days'];
    expect(days.keys, ['2027-01-04', '2027-01-06', '2027-01-11', '2027-01-12']);
  });

  test('shapes are ordered [lon, lat] pairs', () {
    expect(shapes, {
      's1': [
        [-4.7, 41.6],
        [-4.71, 41.61],
      ],
    });
  });

  test('the version only depends on the content', () {
    expect(sampleGtfs().data['version'], data['version']);
  });

  test('empty or expired feeds are refused', () {
    validate(data, DateTime(2027, 1, 11));
    expect(() => validate(data, DateTime(2028)), throwsFormatException);
    final empty = buildGtfs({...sampleTables(), 'trips': []}, prefix: 'city', provinceOf: (_) => '47').data;
    expect(() => validate(empty, DateTime(2027, 1, 11)), throwsFormatException);
  });
}
