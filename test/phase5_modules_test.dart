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

  group('SecondClass real-server parsers, warnings & web detail URI', () {
    test('parses real getXf, ActivityForStu, and uppercase messageList payloads', () {
      final SecondClassCreditItem credit = SecondClassCreditItem.fromJson(
        const <String, dynamic>{
          'hdmc': '主题健步打卡活动',
          'score': '2.00',
          'allxs': 2.0,
          'ekey': '壮',
          'submk': '体',
          'xnxq': '2026-2027-1',
          'czsj': '2026-10-28 16:56',
          'name': '完成要求2次',
        },
      );
      expect(credit.title, '主题健步打卡活动');
      expect(credit.category, FiveEduCategory.ti);
      expect(credit.hours, 2.0);
      expect(credit.term, '2026-2027-1');

      final SecondClassActivity act = SecondClassActivity.fromServerJson(
        const <String, dynamic>{
          'acid': 'ACT_1001',
          'name': '强化宿舍安全团日活动',
          'body': '安全用电科普',
          'startdatetime': '2026-12-21 18:30:00',
          'location': '5j102',
          'ekey': '正 德',
          'hdxs': 4,
          'bmcount': 22,
          'hdjbmc': '班级',
          'zzmc': '车辆264',
          'acstatus': 5,
        },
      );
      expect(act.id, 'ACT_1001');
      expect(act.title, '强化宿舍安全团日活动');
      expect(act.category, FiveEduCategory.de);
      expect(act.hoursText, '4');
      expect(act.enrolledCount, 22);
      expect(act.statusText, '报名中');

      final SecondClassNotice notice = SecondClassNotice.fromServerJson(
        const <String, dynamic>{
          'ID': 'N_01',
          'TITLE': '关于第二课堂共性问题与解决办法',
          'NEWSDATE': '2025-11-22 04:33:35',
          'ZZMC': '校第二课堂运营中心',
        },
      );
      expect(notice.id, 'N_01');
      expect(notice.title, contains('共性问题'));
      expect(notice.sender, '校第二课堂运营中心');
    });

    test('detects five-education gaps even when total hours exceed target', () {
      final SecondClassOverview ov = SecondClassOverview(
        profile: const SecondClassProfile(major: '机器人工程', className: '机器人241'),
        items: const <SecondClassCreditItem>[
          SecondClassCreditItem(title: '德育项目', categoryName: '德', hours: 18),
          SecondClassCreditItem(title: '智育项目', categoryName: '智', hours: 60),
          SecondClassCreditItem(title: '体育项目', categoryName: '体', hours: 40),
          SecondClassCreditItem(title: '美育项目', categoryName: '美', hours: 40),
          SecondClassCreditItem(title: '劳育项目', categoryName: '劳', hours: 22),
        ],
        notices: const <SecondClassNotice>[],
        pendingApprovals: 0,
        fetchedAt: DateTime(2026, 12, 17),
      );
      final warn = ov.evaluateWarning(const SecondClassWarningConfig());
      expect(warn.isWarning, isTrue);
      expect(warn.totalHours, 180);
      expect(warn.categoryGaps[FiveEduCategory.de], 22);
      expect(warn.categoryGaps[FiveEduCategory.lao], 18);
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
