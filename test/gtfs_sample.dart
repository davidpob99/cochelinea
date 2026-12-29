import '../tool/build_gtfs.dart';

/// Line 2: two normal trips and one variant on Mon 11 and Tue 12 Jan 2027, plus a night
/// trip past 24:00. DST starts on 28 Mar, which also has the normal service.
Map<String, List<Row>> sampleTables() => {
  for (final MapEntry(:key, :value) in {
    'agency': 'agency_id,agency_name,agency_timezone\n1,City Bus,Europe/Madrid\n',
    'routes':
        'route_id,agency_id,route_short_name,route_long_name,route_color,route_text_color\n'
        '2,1,2,North - South,F5C636,000000\n',
    'stops':
        'stop_id,stop_code,stop_name,stop_lat,stop_lon\n'
        'a,10,"Plaza Mayor, 1",41.60,-4.70\n'
        'b,11,Station,41.61,-4.71\n'
        'c,12,South,41.62,-4.72\n'
        'd,13,Hospital,41.63,-4.73\n'
        'unused,14,Unused,41.64,-4.74\n',
    'trips':
        'route_id,service_id,trip_id,trip_headsign,direction_id,shape_id\n'
        '2,W,t1,SOUTH,0,s1\n'
        '2,W,t2,SOUTH,0,s1\n'
        '2,W,variant,HOSPITAL,0,s2\n'
        '2,W,night,SOUTH,0,s1\n',
    'stop_times':
        'trip_id,arrival_time,departure_time,stop_id,stop_sequence\n'
        't1,08:00:00,08:00:00,a,1\nt1,08:10:00,08:10:00,b,2\nt1,08:20:00,08:20:00,c,3\n'
        't2,09:00:00,09:00:00,a,1\nt2,09:10:00,09:10:00,b,2\nt2,09:20:00,09:20:00,c,3\n'
        'variant,10:00:00,10:00:00,a,1\nvariant,10:05:00,10:05:00,d,2\n'
        'night,24:50:00,24:50:00,a,1\nnight,25:00:00,25:00:00,b,2\nnight,25:10:00,25:10:00,c,3\n',
    'calendar_dates': 'service_id,date,exception_type\nW,20270111,1\nW,20270112,1\nW,20270328,1\n',
    'shapes':
        'shape_id,shape_pt_lat,shape_pt_lon,shape_pt_sequence\n'
        's1,41.61,-4.71,2\ns1,41.60,-4.70,1\ns2,41.6,-4.7,1\n',
  }.entries)
    key: parseTable(value),
};

Output sampleGtfs() => buildGtfs(sampleTables(), prefix: 'city', provinceOf: (_) => '47');
