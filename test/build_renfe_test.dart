import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import '../tool/build_gtfs.dart';
import '../tool/build_renfe.dart';

const _calendar = 'service_id,monday,tuesday,wednesday,thursday,friday,saturday,sunday,start_date,end_date\n';

/// The C1 of León, both ways. Padded as in the real feed.
final cercanias = {
  for (final MapEntry(:key, :value) in {
    'routes':
        'route_id,route_short_name,route_long_name,route_type,route_color,route_text_color   \n'
        '47T0001C1,C1  ,Universidad      -Cistierna     ,2,D7001E,FFFFFF    \n'
        '47T0002C1,C1  ,Cistierna        -Universidad   ,2,D7001E,FFFFFF    \n',
    'stops':
        'stop_id,stop_name,stop_lat,stop_lon\n'
        '05803,Universidad,42.61,-5.56\n05777,Villaquilambre,42.64,-5.55\n05761,Cistierna,42.80,-5.13\n',
    'trips':
        'route_id,service_id,trip_id,trip_headsign,shape_id\n'
        '47T0001C1,L,out,   ,47_C1\n47T0002C1,L,back,   ,47_C1_INV\n',
    'stop_times':
        'trip_id,arrival_time,departure_time,stop_id,stop_sequence\n'
        'out,08:00:00,08:00:00,05803,001\nout,08:10:00,08:10:00,05777,002\nout,09:00:00,09:00:00,05761,003\n'
        'back,10:00:00,10:00:00,05761,001\nback,11:00:00,11:00:00,05803,002\n',
    'calendar': '${_calendar}L,1,0,0,0,0,0,0,20270111,20270111\n',
    'shapes': 'shape_id,shape_pt_lat,shape_pt_lon,shape_pt_sequence\n47_C1,42.61,-5.56,1\n',
  }.entries)
    key: parseTable(value),
};

final longDistance = {
  for (final MapEntry(:key, :value) in {
    'routes':
        'route_id,agency_id,route_short_name,route_color\n'
        '1050010600VRN,1071,Regional,F2F5F5\n1700010600AV008,1071,AVANT,F2F5F5\n'
        '1700010600AVE,1071,AVE,F2F5F5\n1700082100VRE,1071,Regional,F2F5F5\n1700070200VRE,1071,Regional,F2F5F5\n',
    'stops':
        'stop_id,stop_name,stop_lat,stop_lon\n'
        '10500,Medina,41.31,-4.90\n10502,Matapozuelos,41.42,-4.80\n10600,Valladolid,41.64,-4.72\n'
        '17000,Madrid,40.47,-3.68\n70200,Guadalajara,40.64,-3.18\n82100,Soria,41.75,-2.47\n',
    'trips':
        'route_id,service_id,trip_id,trip_short_name\n'
        '1050010600VRN,W,prox,38001\n1700010600AV008,W,avant,08069\n1700010600AVE,W,ave,04001\n'
        '1700082100VRE,W,soria,17300\n1700070200VRE,W,outside,17900\n'
        // The same train as "soria" over part of its way, one more day.
        '1700082100VRE,X,part,17300\n',
    'stop_times':
        'trip_id,arrival_time,departure_time,stop_id,stop_sequence,pickup_type,drop_off_type\n'
        'prox,7:00:00,7:00:00,10500,1,0,1\nprox,7:10:00,7:10:00,10502,2,1,1\nprox,7:30:00,7:30:00,10600,3,1,0\n'
        'avant,8:00:00,8:00:00,17000,1,0,1\navant,9:00:00,9:00:00,10600,2,1,0\n'
        'ave,8:00:00,8:00:00,17000,1,0,1\nave,9:00:00,9:00:00,10600,2,1,0\n'
        'soria,8:00:00,8:00:00,17000,1,0,1\nsoria,8:40:00,8:41:00,70200,2,0,1\nsoria,11:00:00,11:00:00,82100,3,1,0\n'
        'outside,8:00:00,8:00:00,17000,1,0,1\noutside,8:40:00,8:40:00,70200,2,1,0\n'
        'part,8:41:00,8:41:00,70200,1,0,1\npart,11:00:00,11:00:00,82100,2,1,0\n',
    'calendar': '${_calendar}W,1,0,0,0,0,0,0,20270111,20270111\nX,1,1,0,0,0,0,0,20270111,20270112\n',
    'calendar_dates': 'service_id,date,exception_type\nW,20270113,1\n',
  }.entries)
    key: parseTable(value),
};

const provinces = {'10500': '47', '10502': '47', '10600': '47', '82100': '42'};

void main() {
  final (:data, :shapes) = buildRenfe(cercanias, longDistance, provinces);
  final schedule = data['schedule'] as Map;
  Map line(String id) => (data['lines'] as List).singleWhere((l) => l['id'] == 'renfe:$id');

  /// Trip ids running on a day.
  Set<String> on(String day) => {
    for (final [id, service, _, _] in schedule['trips'])
      if ((schedule['services'][day] as List? ?? const []).contains(service)) id as String,
  };

  test('only the products wanted, with a stop in the region', () {
    expect(
      {for (final l in data['lines']) l['id']},
      {'renfe:47C1', 'renfe:PR-10500-10600', 'renfe:AV-10600-17000', 'renfe:R-17000-82100', 'renfe:R-70200-82100'},
    );
    expect([for (final o in data['operators']) o['name']], ['Cercanías', 'Proximidad', 'Regional', 'Avant']);
  });

  test('both ways are the same line', () {
    expect(line('47C1')['name'], 'Universidad - Cistierna');
    expect({for (final r in data['routes']) r['id']: r['headsign']}, containsPair('renfe:47C1-0', 'Cistierna'));
    expect(data['route_stops']['renfe:47C1-1'], ['renfe:05761', 'renfe:05803']);
    expect(shapes.keys, ['47_C1']);
  });

  test('lines have a name and a readable color', () {
    expect(line('R-17000-82100')['name'], 'Madrid - Soria');
    expect(line('PR-10500-10600')['code'], 'PR');
    for (final l in data['lines']) {
      expect(l['color'], l['id'] == 'renfe:47C1' ? 'D7001E' : '7A1F6B', reason: l['id']);
    }
  });

  test('a repeated train is only kept the days the longer one does not run', () {
    expect(on('2027-01-11'), {'out', 'back', 'prox', 'avant', 'soria'});
    expect(on('2027-01-12'), {'part'});
    expect(on('2027-01-13'), {'prox', 'avant', 'soria'});
  });

  test('technical stops are left out and the others keep their limits', () {
    expect(data['route_stops']['renfe:PR-10500-10600-0'], ['renfe:10500', 'renfe:10600']);
    final soria = (schedule['patterns'] as List).firstWhere((p) => p['route'] == 'renfe:R-17000-82100-0');
    expect(soria['no_alight'], [1]);
    expect(soria.containsKey('no_board'), false);
    expect(schedule['max_speed'], 270);
  });

  test('stations out of the region have no province; the halts of León do', () {
    final province = {for (final s in data['stops']) s['id']: s['province_id']};
    expect(province['renfe:17000'], isNull);
    expect(province['renfe:82100'], '42');
    expect(province['renfe:05777'], '24');
  });

  test('big tables are filtered by their first field', () {
    expect(
      keepRows(utf8.encode('id,name\n47a ,León\n10a,Madrid\n47b,x'), (id) => id.startsWith('47')),
      'id,name\n47a ,León\n47b,x\n',
    );
  });

  test('provinces are read from the list of stations', () {
    const names = ['ÁVILA', 'BURGOS', 'LEÓN', 'PALENCIA', 'SALAMANCA', 'SEGOVIA', 'SORIA', 'VALLADOLID', 'ZAMORA'];
    final csv = [
      '"CODIGO";"DESCRIPCION";"PROVINCIA"',
      for (final (i, n) in names.indexed) '"0100$i";"X; Y";"$n"',
      '"17000";"MADRID";"MADRID"',
    ].join('\r\n');
    for (final bytes in [utf8.encode(csv), latin1.encode(csv)]) {
      final found = readProvinces(bytes);
      expect(found, hasLength(9));
      expect((found['01000'], found['01002']), ('5', '24'));
    }
    expect(() => readProvinces(utf8.encode('"CODIGO";"PROVINCIA"\n"1";"SORIA"')), throwsFormatException);
  });
}
