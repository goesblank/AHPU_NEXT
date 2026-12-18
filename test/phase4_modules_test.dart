import 'package:ahpu_next/features/academic/academic_controller.dart';
import 'package:ahpu_next/features/academic/academic_models.dart';
import 'package:ahpu_next/features/electricity/electricity_controller.dart';
import 'package:ahpu_next/features/electricity/electricity_models.dart';
import 'package:ahpu_next/features/timetable/eams_parser.dart';
import 'package:ahpu_next/features/timetable/timetable_models.dart';
import 'package:flutter_test/flutter_test.dart';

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
    });
  });
}
