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

  test('the routes of a line split into variants are joined, without those that do not run', () {
    final data = buildGtfs(
      {
        ...sampleTables(),
        'routes': parseTable(
          'route_id,agency_id,route_short_name,route_long_name\n'
          '10011,1,1,North (1) > South(3) \n10022,1,1,South (3 > North (1)\n10031,1,1,Station (2) > South (3)\n'
          '20011,1,2,Idle (1) > South (3)\n20022,1,2,South (3) > Idle (1)\n',
        ),
        'trips': parseTable(
          'route_id,service_id,trip_id,trip_headsign\n'
          '10011,W,t1,SOUTH\n10011,W,t2,SOUTH\n10011,W,night,SOUTH\n10031,W,variant,SOUTH\n',
        ),
      },
      prefix: 'city',
      provinceOf: (_) => '47',
    ).data;
    expect([for (final l in data['lines']) (l['id'], l['code'], l['name'])], [('city:10011', '1', 'North - South')]);
    expect(
      [for (final r in data['routes']) (r['id'], r['line_id'], r['name'], r['headsign'], r['is_main'])],
      [
        ('city:10011-0', 'city:10011', 'North - South', 'SOUTH', true),
        ('city:10031-0', 'city:10011', 'Station - South', 'SOUTH', false),
      ],
    );
  });

  test('without a stop code, the number in the URL is used', () {
    final stops = parseTable('stop_id,stop_name,stop_lat,stop_lon,stop_url\na,A,41.6,-4.7,http://example.com/45\n');
    final data = buildGtfs({...sampleTables(), 'stops': stops}, prefix: 'city', provinceOf: (_) => '47').data;
    expect(data['stops'][0]['code'], '45');
  });

  test('merging days keeps each day with its departures', () {
    // The same trip on two days with another id, and one more trip on the second day.
    Map build({required bool mergeDays}) => buildGtfs(
      {
        ...sampleTables(),
        'trips': parseTable('route_id,service_id,trip_id,trip_headsign\n2,M,m1,SOUTH\n2,T,t1,SOUTH\n2,T,t2,SOUTH\n'),
        'stop_times': parseTable(
          'trip_id,arrival_time,departure_time,stop_id,stop_sequence\n'
          'm1,08:00:00,08:00:00,a,0\nm1,08:10:00,08:10:00,b,1\n'
          't1,08:00:00,08:00:00,a,0\nt1,08:10:00,08:10:00,b,1\n'
          't2,09:00:00,09:00:00,a,0\nt2,09:10:00,09:10:00,b,1\n',
        ),
        'calendar_dates': parseTable('service_id,date,exception_type\nM,20270111,1\nT,20270112,1\n'),
      },
      prefix: 'city',
      provinceOf: (_) => '47',
      mergeDays: mergeDays,
    ).data['schedule'];
    List<int> starts(Map s, String day) => [
      for (final [_, service, _, int start] in s['trips'])
        if ((s['services'][day] as List).contains(service)) start,
    ]..sort();

    final merged = build(mergeDays: true), plain = build(mergeDays: false);
    expect(merged['trips'], hasLength(2));
    expect(plain['trips'], hasLength(3));
    expect(starts(merged, '2027-01-11'), [28800]);
    expect(starts(merged, '2027-01-12'), [28800, 32400]);
    for (final day in ['2027-01-11', '2027-01-12']) {
      expect(starts(merged, day), starts(plain, day));
    }
  });

  test('a service day starts at noon minus 12 h, also on DST changes', () {
    final days = schedule['days'] as Map;
    expect(days['2027-01-11'], DateTime.utc(2027, 1, 10, 23).millisecondsSinceEpoch ~/ 1000);
    expect(days['2027-03-28'], DateTime.utc(2027, 3, 27, 22).millisecondsSinceEpoch ~/ 1000);
  });

  test('calendar.txt weekdays and exceptions are combined', () {
    final schedule = buildGtfs(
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
    ).data['schedule'];
    expect(
      [
        for (final e in (schedule['services'] as Map).entries)
          if ((e.value as List).isNotEmpty) e.key,
      ],
      ['2027-01-04', '2027-01-06', '2027-01-11', '2027-01-12'],
    );
    // The days without service are in the timetable too.
    expect(schedule['days'], hasLength(9));
    expect(schedule['services']['2027-01-05'], isEmpty);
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
    final idle = buildGtfs(
      {
        ...sampleTables(),
        'calendar': parseTable(
          'service_id,monday,tuesday,wednesday,thursday,friday,saturday,sunday,start_date,end_date\n'
          'W,0,0,0,0,0,0,0,20270101,20281231\n',
        ),
      },
      prefix: 'city',
      provinceOf: (_) => '47',
    ).data;
    expect(() => validate(idle, DateTime(2028)), throwsFormatException, reason: 'nothing runs any more');
    final empty = buildGtfs({...sampleTables(), 'trips': []}, prefix: 'city', provinceOf: (_) => '47').data;
    expect(() => validate(empty, DateTime(2027, 1, 11)), throwsFormatException);
  });
}
