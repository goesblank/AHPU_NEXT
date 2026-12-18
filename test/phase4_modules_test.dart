import 'dart:typed_data';

import 'package:ahpu_next/core/auth/ahpu_auth_engine.dart';
import 'package:ahpu_next/core/config/campus_config.dart';
import 'package:ahpu_next/core/net/campus_net.dart';
import 'package:ahpu_next/core/net/http_pool.dart';
import 'package:ahpu_next/core/storage/hot_cache.dart';
import 'package:ahpu_next/core/storage/secure_vault.dart';
import 'package:ahpu_next/features/academic/academic_controller.dart';
import 'package:ahpu_next/features/academic/academic_models.dart';
import 'package:ahpu_next/features/electricity/electricity_controller.dart';
import 'package:ahpu_next/features/electricity/electricity_models.dart';
import 'package:ahpu_next/features/timetable/eams_parser.dart';
import 'package:ahpu_next/features/timetable/timetable_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _AcademicStubAdapter implements HttpClientAdapter {
  _AcademicStubAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);
}

ResponseBody _htmlResp(
  String body, {
  int status = 200,
  Map<String, List<String>> headers = const <String, List<String>>{},
}) => ResponseBody.fromString(
  body,
  status,
  headers: <String, List<String>>{
    'content-type': <String>['text/html; charset=utf-8'],
    ...headers,
  },
);

void main() {
  group('EamsParser teacher-name fix & timetable parsing', () {
    test('resolves actTeachers JS array instead of literal actTeacherName.join', () {
      const String sampleHtml = r'''
      <script>
        var teachers = [{id:101,name:"张教授",lab:false},{id:102,name:"李讲师",lab:false}];
        var actTeachers = [{id:101,name:"张教授",lab:false},{id:102,name:"李讲师",lab:false}];
        var actTeacherId = [];
        var actTeacherName = [];
        activity = new TaskActivity(
          actTeacherId.join(','),
          actTeacherName.join(','),
          "47310010(01)",
          "机器视觉(01)",
          "512",
          "X512(国际工程师学院)",
          "01111111100000000000000",
          null,
          null,
          "",
          ""
        );
        index = 1*unitCount+0;
        table0.activities[index][table0.activities[index].length]=activity;
        index = 1*unitCount+1;
        table0.activities[index][table0.activities[index].length]=activity;
      </script>
      <table>
        <tr><th>序号</th><th>课程代码</th><th>课程名称</th><th>学分</th><th>课程序号</th><th>任课教师</th></tr>
        <tr><td>1</td><td>47310010</td><td>机器视觉</td><td>3.0</td><td>01</td><td>张教授</td></tr>
      </table>
      ''';

      final List<CourseItem> courses = EamsParser.parseCourseTableHtml(
        sampleHtml,
      );
      expect(courses.length, 1);
      final CourseItem c = courses.first;
      expect(c.name, '机器视觉');
      expect(c.credit, 3.0);
      expect(c.slots.length, 1);
      final CourseSlot slot = c.slots.first;
      expect(slot.dayOfWeek, 2); // dayIdx=1 -> 周二
      expect(slot.startNode, 1);
      expect(slot.endNode, 2);
      expect(slot.room, 'X512(国际工程师学院)');
      expect(slot.teacher, '张教授、李讲师');
      expect(slot.teacher, isNot(contains('actTeacherName')));
      expect(slot.weeks, <int>[1, 2, 3, 4, 5, 6, 7, 8]);
    });

    test('falls back to bottom HTML teacher column when JS array is absent', () {
      const String html = r'''
      <script>
        activity = new TaskActivity(
          actTeacherId.join(','),
          actTeacherName.join(','),
          "1001(02)",
          "单片机原理(02)",
          "315",
          "X315",
          "01111000000000000000",
          null,
          null,
          "",
          ""
        );
        index = 2*unitCount+2;
      </script>
      <table>
        <tr><th>课程名称</th><th>课程序号</th><th>学分</th><th>授课教师</th></tr>
        <tr><td>单片机原理</td><td>02</td><td>2.5</td><td>王老师</td></tr>
      </table>
      ''';
      final List<CourseItem> courses = EamsParser.parseCourseTableHtml(html);
      expect(courses.single.slots.single.teacher, '王老师');
    });

    test('sanitizes dirty cached teacher expressions on deserialization', () {
      final CourseSlot slot = CourseSlot.fromJson(<String, dynamic>{
        'dayOfWeek': 1,
        'startNode': 1,
        'endNode': 2,
        'weeks': <int>[1, 2],
        'teacher': 'actTeacherName.join(,)',
        'room': 'X108',
      });
      expect(slot.teacher, isEmpty);
    });

    test('parses scheduled and unscheduled exams cleanly', () {
      const String html = '''
      <table>
        <tr><th>课程代码</th><th>课程名称</th><th>考试日期</th><th>考试时间</th><th>考试地点</th><th>座位号</th><th>考试情况</th></tr>
        <tr><td>C01</td><td>机器视觉</td><td>2026-12-13</td><td>15:00-17:00</td><td>X207</td><td>2</td><td>正常</td></tr>
        <tr><td>C02</td><td>课程设计</td><td></td><td></td><td></td><td></td><td>待定</td></tr>
      </table>
      ''';
      final parsed = EamsParser.parseExamTableHtml(html);
      expect(parsed.exams.length, 1);
      expect(parsed.exams.first.courseName, '机器视觉');
      expect(parsed.exams.first.room, 'X207');
      expect(parsed.exams.first.seat, '2');
      expect(parsed.unscheduled.length, 1);
      expect(parsed.unscheduled.first.courseName, '课程设计');
    });

    test('parses only 我的教学任务 and ignores 学期上课列表 table', () {
      const String html = '''
      <div>我的教学任务</div>
      <table>
        <tr>
          <th>课程序号</th><th>课程名称</th><th>考试类型</th><th>考试日期</th>
          <th>考试时间</th><th>考试地点</th><th>座位号</th><th>考试情况</th>
          <th>备注</th><th>批次</th><th>时间已过</th>
        </tr>
        <tr>
          <td>19370070.03</td><td>机器视觉</td><td>期末考试</td><td>2026-12-13</td>
          <td>15:00~17:00</td><td>X207</td><td>2</td><td>正常</td>
          <td></td><td>人工智能学院非考试周自行考试</td><td>是</td>
        </tr>
      </table>
      <div>学期上课列表</div>
      <table>
        <tr><th>课程序号</th><th>课程名称</th><th>任课教师</th><th>学分</th></tr>
        <tr><td>19310140.01</td><td>常规上课课程不应出现</td><td>王老师</td><td>3.0</td></tr>
      </table>
      ''';
      final parsed = EamsParser.parseExamTableHtml(html);
      expect(parsed.exams, hasLength(1));
      expect(parsed.exams.first.courseName, '机器视觉');
      expect(parsed.exams.first.timeRange, '15:00-17:00');
      expect(parsed.exams.first.batchName, '人工智能学院非考试周自行考试');
      expect(parsed.unscheduled, isEmpty);
    });
  });

  group('Electricity parsing & natural-day aggregation', () {
    test('parses yuan balance and aggregates 7/30 daily points', () {
      final double yuan = ElectricityController.parseRoomInfoResponse(
        '{"query_elec_roominfo":{"retcode":"0","errmsg":"剩余电费:23.47元"}}',
      );
      expect(yuan, closeTo(23.47, 0.001));

      final DateTime now = DateTime(2026, 12, 17, 18, 0);
      final List<ElecRecord> records = <ElecRecord>[
        ElecRecord(balanceYuan: 40.0, recordedAt: DateTime(2026, 12, 1, 9)),
        ElecRecord(balanceYuan: 30.0, recordedAt: DateTime(2026, 12, 15, 10)),
        ElecRecord(balanceYuan: 28.5, recordedAt: DateTime(2026, 12, 15, 20)),
        ElecRecord(balanceYuan: 23.47, recordedAt: now),
      ];
      final List<DailyElecPoint> days7 = AhpuDormCatalog.aggregateDaily(
        records,
        days: 7,
        now: now,
      );
      final List<DailyElecPoint> days30 = AhpuDormCatalog.aggregateDaily(
        records,
        days: 30,
        now: now,
      );
      expect(days7.length, 2);
      expect(days7.first.balanceYuan, closeTo(28.5, 0.001));
      expect(days30.length, 3);
    });
  });

  group('Academic & Scores bundle parser', () {
    test('merges plan credits with per-term official GPA and score rows', () {
      const String planHtml = '''
      <table>
        <tr><td>学号：</td><td>202512340001</td><td>要求学分/实修学分：</td><td>171 / 154</td></tr>
        <tr><td>平均学分绩点：</td><td>2.84</td><td></td><td></td></tr>
      </table>
      ''';
      const String gradeHtml = '''
      <table>
        <tr><th>学年度</th><th>学期</th><th>门数</th><th>总学分</th><th>平均绩点</th></tr>
        <tr><td>2026-2027</td><td>1</td><td>1</td><td>1</td><td>4.00</td></tr>
        <tr><th>在校汇总</th><th>65</th><th>118</th><th>2.84</th></tr>
      </table>
      <table>
        <tr><th>学年学期</th><th>课程代码</th><th>课程名称</th><th>课程类别</th><th>学分</th><th>平时成绩</th><th>期末成绩</th><th>最终</th><th>绩点</th></tr>
        <tr><td>2026-2027 1</td><td>47310010</td><td>美育实践</td><td>通识选修</td><td>1</td><td>--</td><td>优秀</td><td>优秀</td><td>4.0</td></tr>
      </table>
      ''';
      final AcademicSnapshot snap = AcademicController.parseAcademicBundle(
        planHtml: planHtml,
        gradeHistoryHtml: gradeHtml,
      );
      expect(snap.overallGpa, '2.84');
      expect(snap.requiredCredits, '171');
      expect(snap.earnedCredits, '154');
      expect(snap.termStats.length, 1);
      expect(snap.termStats.first.term, '2026-2027-1');
      expect(snap.termStats.first.gpa, '4.00');
      expect(snap.scores.single.courseName, '美育实践');
      expect(snap.scores.single.passed, isTrue);
      expect(snap.hasGradeDetails, isTrue);
      expect(snap.gradeSyncWarning, isNull);
    });

    test('parses single-semester freshman table without 学年学期 column & ignores summary rows', () {
      const String planHtml = '''
      <table>
        <tr><td>要求学分/实修学分：</td><td>165 / 47.5</td></tr>
        <tr><td>平均学分绩点：</td><td>4</td></tr>
      </table>
      ''';
      const String singleTermHtml = '''
      <table>
        <tr><th>课程代码</th><th>课程名称</th><th>学分</th><th>总评</th><th>绩点</th></tr>
        <tr><td>10001</td><td>高等数学A1</td><td>5.0</td><td>92</td><td>4.2</td></tr>
        <tr><td>10002</td><td>思想道德与法治</td><td>3.0</td><td>优秀</td><td>4.5</td></tr>
        <tr><td></td><td>合计</td><td>8.0</td><td>--</td><td>--</td></tr>
      </table>
      ''';
      final AcademicSnapshot snap = AcademicController.parseAcademicBundle(
        planHtml: planHtml,
        gradeHistoryHtml: singleTermHtml,
        fallbackTerm: '2026-2027学年 第1学期',
      );
      expect(snap.overallGpa, '4');
      expect(snap.earnedCredits, '47.5');
      expect(snap.courseCount, 2);
      expect(snap.scores.map((ScoreRecord s) => s.term).toSet(), <String>{
        '2026-2027-1',
      });
      expect(snap.scores.first.score, '92');
      expect(snap.scores.last.score, '优秀');
      expect(snap.termStats.single.term, '2026-2027-1');
    });

    test('extractSemesterHint reads selected semester option from person.action', () {
      const String entryHtml = '''
      <select name="semesterId">
        <option value="420">2025-2026 2</option>
        <option value="421" selected="selected">2026-2027学年 第1学期</option>
      </select>
      ''';
      final hint = AcademicController.extractSemesterHint(entryHtml);
      expect(hint.semesterId, '421');
      expect(hint.termLabel, '2026-2027-1');
    });

    test('refresh falls back to person!search.action and never overwrites cached scores on rate limit',
        () async {
      bool simulateRateLimit = false;
      final List<String> requestedPaths = <String>[];

      const String planHtml = '''
      <table>
        <tr><td>要求学分/实修学分：</td><td>165 / 47.5</td></tr>
        <tr><td>平均学分绩点：</td><td>4</td></tr>
      </table>
      ''';
      const String entryHtml = '''
      <select name="semesterId">
        <option value="421" selected="selected">2026-2027 1</option>
      </select>
      ''';
      const String searchHtml = '''
      <table>
        <tr><th>课程代码</th><th>课程名称</th><th>学分</th><th>最终成绩</th><th>绩点</th></tr>
        <tr><td>M101</td><td>线性代数</td><td>3.0</td><td>90</td><td>4.0</td></tr>
      </table>
      ''';

      final CampusNetDetector detector = CampusNetDetector(
        cache: HotCache.inMemory(),
        probe: () async => true,
      );
      final _AcademicStubAdapter adapter = _AcademicStubAdapter((RequestOptions opt) async {
        final Uri uri = opt.uri;
        requestedPaths.add('${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}');
        if (uri.path.contains('/authserver/checkNeedCaptcha.htl')) {
          return _htmlResp('false');
        }
        if (uri.path.contains('/authserver/login')) {
          if (opt.method == 'POST') {
            return _htmlResp(
              '',
              status: 302,
              headers: <String, List<String>>{
                'location': <String>[
                  'http://${CampusHosts.jwxt}/ahpu/login.action?ticket=ST-AC',
                ],
                'set-cookie': <String>['CASTGC=TGT-AC; Path=/authserver'],
              },
            );
          }
          return _htmlResp(
            '<form id="pwdFromId"><input name="execution" value="e1"/><input id="pwdEncryptSalt" value="1234567890abcdef"/></form>',
          );
        }
        if (uri.path.endsWith('/ahpu/login.action')) {
          return _htmlResp('<html>EAMS</html>');
        }
        if (uri.path.endsWith('/ahpu/myPlanCompl.action')) {
          return _htmlResp(planHtml);
        }
        if (simulateRateLimit) {
          return _htmlResp('<div>请不要过快点击</div>');
        }
        if (uri.path.endsWith('/ahpu/teach/grade/course/person.action')) {
          return _htmlResp(entryHtml);
        }
        if (uri.path.endsWith('/ahpu/teach/grade/course/person!historyCourseGrade.action')) {
          return _htmlResp('<table><tr><th>学年学期</th><th>课程名称</th><th>学分</th></tr></table>');
        }
        if (uri.path.endsWith('/ahpu/teach/grade/course/person!search.action') &&
            uri.queryParameters['semesterId'] == '421') {
          return _htmlResp(searchHtml);
        }
        return _htmlResp('not found', status: 404);
      });

      final HotCache cache = HotCache.inMemory();
      final AhpuAuthEngine auth = AhpuAuthEngine(
        pool: HttpPool.forTesting(detector: detector, campusAdapter: adapter),
        vault: SecureVault.inMemory(),
        jwxtMinInterval: Duration.zero,
      );
      await auth.bindCredentials(
        studentId: '202512340001',
        password: 'secret',
        verifyOnline: false,
      );
      final AcademicController controller = AcademicController(
        auth: auth,
        cache: cache,
        rateLimitRetryDelay: Duration.zero,
      );

      // 首次拉取：historyCourseGrade 空表 -> 自动预热 person.action -> 回退 person!search.action?semesterId=421 成功
      await controller.refresh();
      expect(controller.snapshot, isNotNull);
      expect(controller.snapshot!.scores, hasLength(1));
      expect(controller.snapshot!.scores.single.courseName, '线性代数');
      expect(controller.snapshot!.scores.single.term, '2026-2027-1');
      expect(controller.snapshot!.gradeSyncWarning, isNull);
      expect(controller.snapshot!.hasGradeDetails, isTrue);
      expect(
        requestedPaths,
        contains('/ahpu/teach/grade/course/person.action'),
      );
      expect(
        requestedPaths,
        contains('/ahpu/teach/grade/course/person!search.action?semesterId=421'),
      );

      // 二次拉取命中限流：必须保留旧缓存成绩不归零，并置位 gradeSyncWarning
      simulateRateLimit = true;
      await controller.refresh();
      expect(controller.snapshot!.scores, hasLength(1));
      expect(controller.snapshot!.gradeSyncWarning, isNotNull);
      expect(controller.error, isNotNull);
    });
  });
}
