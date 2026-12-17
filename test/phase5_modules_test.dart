import 'package:ahpu_next/features/bulletin/bulletin_controller.dart';
import 'package:ahpu_next/features/campus_map/campus_map_data.dart';
import 'package:ahpu_next/features/library/library_controller.dart';
import 'package:ahpu_next/features/second_class/second_class_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Bulletin Webplus parser', () {
    test('extracts article links, titles, and dates cleanly', () {
      const String html = '''
      <ul>
        <li><a href="/2026/1210/c102a55890/page.htm">关于2026-2027学年第一学期期末考试安排的通知</a><span>2026-12-10</span></li>
      </ul>
      ''';
      final List<BulletinItem> items = BulletinController.parseWebplusListHtml(
        html,
        baseUri: Uri.parse('https://example.org/'),
        source: BulletinSource.jwc,
      );
      expect(items.length, 1);
      expect(items.first.title, contains('期末考试安排'));
      expect(items.first.date, '2026-12-10');
      expect(items.first.url, 'https://example.org/2026/1210/c102a55890/page.htm');
    });
  });

  group('Library Chaoxing OPAC parser', () {
    test('parses books and shelf availability counts', () {
      final parsed = LibraryController.parseChaoxingSearch(<String, Object?>{
        'success': true,
        'data': <String, Object?>{
          'numFound': 1,
          'searchResult': <Map<String, Object?>>[
            <String, Object?>{
              'recordId': 'R100',
              'title': '机器人学导论',
              'author': 'John Craig',
              'publisher': '机械工业出版社',
              'publishYear': '2023',
              'callNoOne': 'TP242/C88',
              'onShelfCountI': 3,
              'physicalCount': 5,
            },
          ],
        },
      });
      expect(parsed.total, 1);
      expect(parsed.books.single.title, '机器人学导论');
      expect(parsed.books.single.availableCount, 3);
      expect(parsed.books.single.callNo, 'TP242/C88');
    });
  });

  group('CampusRoadGraph A* shortest path', () {
    test('finds shortest walking route across graph nodes', () {
      const CampusRoadGraph graph = CampusRoadGraph(
        nodes: <GeoPoint>[
          GeoPoint(118.4050, 31.3375),
          GeoPoint(118.4060, 31.3390),
          GeoPoint(118.4071, 31.3395),
        ],
        adjacency: <int, List<({int to, double distMeters})>>{
          0: <({int to, double distMeters})>[(to: 1, distMeters: 180)],
          1: <({int to, double distMeters})>[
            (to: 0, distMeters: 180),
            (to: 2, distMeters: 120),
          ],
          2: <({int to, double distMeters})>[(to: 1, distMeters: 120)],
        },
      );
      final route = graph.shortestPath(
        const GeoPoint(118.4050, 31.3375),
        const GeoPoint(118.4071, 31.3395),
      );
      expect(route, isNotNull);
      expect(route!.distanceMeters, greaterThan(250));
      expect(route.path.length, greaterThanOrEqualTo(3));
    });
  });

  group('SecondClass warnings & web detail URI', () {
    test('detects five-education gaps even when total hours exceed target', () {
      final SecondClassOverview ov = SecondClassOverview(
        majorLabel: '机器人工程',
        orgCount: 4,
        totalHours: 180,
        byCategory: const <FiveEduCategory, double>{
          FiveEduCategory.de: 18,
          FiveEduCategory.zhi: 60,
          FiveEduCategory.ti: 40,
          FiveEduCategory.mei: 40,
          FiveEduCategory.lao: 22,
        },
        items: const <SecondClassCreditItem>[],
        notices: const <SecondClassNotice>[],
        pendingApprovals: 0,
        fetchedAt: DateTime(2026, 12, 17),
      );
      final warn = ov.evaluateWarning(const GraduationWarningConfig());
      expect(warn.hasWarning, isTrue);
      expect(warn.totalGap, 0);
      expect(warn.gaps[FiveEduCategory.de], 22);
      expect(warn.gaps[FiveEduCategory.lao], 18);
    });

    test('builds valid official web detail URI with JSON info parameter', () {
      const SecondClassActivity act = SecondClassActivity(
        id: 'ACT_9981',
        title: '共享书香',
        orgCode: 'ORG_01',
      );
      final String url = act.officialWebDetailUri.toString();
      expect(url, contains('/yb/#/page_hd/detail/detail?info='));
      expect(url, contains('ACT_9981'));
    });
  });
}
