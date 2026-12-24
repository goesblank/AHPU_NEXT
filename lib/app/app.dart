import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/auth/ahpu_auth_engine.dart';
import '../core/config/app_meta.dart';
import '../core/design/prism.dart';
import '../core/native/native_bridge.dart';
import '../core/net/campus_net.dart';
import '../core/storage/hot_cache.dart';
import '../features/academic/academic_controller.dart';
import '../features/bulletin/bulletin_controller.dart';
import '../features/electricity/electricity_controller.dart';
import '../features/library/library_controller.dart';
import '../features/second_class/second_class_controller.dart';
import '../features/timetable/timetable_controller.dart';
import '../features/weather/weather_controller.dart';
import 'router.dart';
import 'widget_sync.dart';

/// AHPU Next 应用根组件。
///
/// 托管全局外观配置持久化、单帧 GPU 快照换肤容器与 `GoRouter` 主路由。
class AhpuNextApp extends StatefulWidget {
  const AhpuNextApp({
    super.key,
    this.themeController,
    this.authEngine,
    this.netDetector,
    this.weatherController,
    this.electricityController,
    this.timetableController,
    this.academicController,
    this.secondClassController,
    this.bulletinController,
    this.libraryController,
    this.cache,
    this.autoRefreshWeather = true,
  });

  final PrismThemeController? themeController;
  final AhpuAuthEngine? authEngine;
  final CampusNetDetector? netDetector;
  final WeatherController? weatherController;
  final ElectricityController? electricityController;
  final TimetableController? timetableController;
  final AcademicController? academicController;
  final SecondClassController? secondClassController;
  final BulletinController? bulletinController;
  final LibraryController? libraryController;
  final HotCache? cache;
  final bool autoRefreshWeather;

  @override
  State<AhpuNextApp> createState() => _AhpuNextAppState();
}

class _AhpuNextAppState extends State<AhpuNextApp>
    with WidgetsBindingObserver {
  static const String _themeCacheKey = 'theme_config';

  late final HotCache _cache;
  late final PrismThemeController _themeController;
  late final bool _ownsThemeController;
  late final AhpuAuthEngine _authEngine;
  late final CampusNetDetector _netDetector;
  late final WeatherController _weatherController;
  late final ElectricityController _electricityController;
  late final TimetableController _timetableController;
  late final AcademicController _academicController;
  late final SecondClassController _secondClassController;
  late final BulletinController _bulletinController;
  late final LibraryController _libraryController;
  late final GoRouter _router;
  Timer? _widgetSyncTimer;
  int _initialSyncGen = 0;
  String? _lastBoundStudentId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cache = widget.cache ?? HotCache.instance;
    _ownsThemeController = widget.themeController == null;
    if (widget.themeController != null) {
      _themeController = widget.themeController!;
    } else {
      final Object? rawCfg = _cache.getSync<Object>('settings', _themeCacheKey);
      final PrismThemeConfig initial = rawCfg is Map
          ? PrismThemeConfig.fromJson(Map<String, dynamic>.from(rawCfg))
          : const PrismThemeConfig();
      _themeController = PrismThemeController(initial);
    }
    _themeController.addListener(_persistTheme);

    _authEngine = widget.authEngine ?? AhpuAuthEngine.instance;
    _netDetector = widget.netDetector ?? CampusNetDetector.instance;
    _weatherController = widget.weatherController ?? WeatherController.instance;
    _weatherController.hydrateSync();
    _electricityController =
        widget.electricityController ?? ElectricityController.instance;
    _electricityController.hydrateSync();
    _electricityController.addListener(_scheduleWidgetSync);
    _timetableController =
        widget.timetableController ?? TimetableController.instance;
    _timetableController.hydrateSync();
    _timetableController.addListener(_scheduleWidgetSync);
    _weatherController.addListener(_scheduleWidgetSync);
    _themeController.addListener(_scheduleWidgetSync);
    _academicController =
        widget.academicController ?? AcademicController.instance;
    _academicController.hydrateSync();
    _secondClassController =
        widget.secondClassController ?? SecondClassController.instance;
    _secondClassController.hydrateSync();
    _bulletinController =
        widget.bulletinController ?? BulletinController.instance;
    _bulletinController.hydrateSync();
    _libraryController =
        widget.libraryController ?? LibraryController.instance;

    _lastBoundStudentId = _authEngine.credential.value?.studentId;
    _authEngine.credential.addListener(_onCredentialChanged);

    _router = buildAppRouter(
      themeController: _themeController,
      authEngine: _authEngine,
      netDetector: _netDetector,
      weatherController: _weatherController,
      electricityController: _electricityController,
      timetableController: _timetableController,
      academicController: _academicController,
      secondClassController: _secondClassController,
      bulletinController: _bulletinController,
      libraryController: _libraryController,
      enableAutoUpdateCheck: widget.autoRefreshWeather,
    );

    NativeBridge.instance.setRouteHandler(_handleNativeRoute);
    NativeBridge.instance.setSkinImportHandler(_handleIncomingSkinFile);

    if (widget.autoRefreshWeather) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_weatherController.refresh());
        _scheduleWidgetSync();
        unawaited(_loadInstalledSkinsAndPendingImport());
        unawaited(_consumeInitialNativeRoute());
        if (_authEngine.credential.value != null) {
          _triggerStaggeredInitialSync(forceAcademic: false);
        }
      });
    }
  }

  Future<void> _loadInstalledSkinsAndPendingImport() async {
    try {
      await PrismSkinStore.instance.loadInstalledSkins();
      if (mounted) {
        _themeController.notifySkinAssetsReloaded();
      }
    } catch (_) {}
    final String? pendingSkin =
        await NativeBridge.instance.consumePendingSkinPath();
    if (pendingSkin != null && mounted) {
      _handleIncomingSkinFile(pendingSkin);
    }
  }

  void _handleIncomingSkinFile(String filePath) {
    final String trimmed = filePath.trim();
    if (!mounted || trimmed.isEmpty) return;
    _router.go('/');
    unawaited(
      _router.push(
        Uri(
          path: '/settings/appearance',
          queryParameters: <String, String>{'import': trimmed},
        ).toString(),
      ),
    );
  }

  Future<void> _consumeInitialNativeRoute() async {
    final String? route = await NativeBridge.instance.consumePendingRoute();
    if (route != null && mounted) {
      _handleNativeRoute(route);
    }
  }

  void _handleNativeRoute(String route) {
    const Set<String> allowed = <String>{
      '/apps/timetable',
      '/apps/exams',
      '/apps/electricity',
    };
    if (!mounted || !allowed.contains(route)) return;
    final String currentPath =
        _router.routerDelegate.currentConfiguration.uri.path;
    if (currentPath == route) return;
    if (currentPath == '/') {
      unawaited(_router.push(route));
    } else {
      unawaited(_router.pushReplacement(route));
    }
  }

  void _onCredentialChanged() {
    final String? sid = _authEngine.credential.value?.studentId;
    if (sid != null && sid != _lastBoundStudentId) {
      _lastBoundStudentId = sid;
      _triggerStaggeredInitialSync(forceAcademic: true);
    } else if (sid == null) {
      _lastBoundStudentId = null;
      _initialSyncGen++;
    }
  }

  /// 绑定成功或冷启动已绑定且无缓存时，按有序后台队列预同步二课、课表与学业概览（规避并发撞 CAS 与教务限流）。
  void _triggerStaggeredInitialSync({required bool forceAcademic}) {
    if (!widget.autoRefreshWeather) return;
    final int gen = ++_initialSyncGen;
    unawaited(_runInitialSyncQueue(gen: gen, forceAcademic: forceAcademic));
  }

  Future<void> _runInitialSyncQueue({
    required int gen,
    required bool forceAcademic,
  }) async {
    bool isStale() =>
        !mounted ||
        gen != _initialSyncGen ||
        _authEngine.credential.value == null;

    if (isStale()) return;

    // 第一批：二课（非教务域名）与课表（教务）错开学业概览并发
    final List<Future<void>> firstWave = <Future<void>>[];
    if (_secondClassController.overview == null) {
      firstWave.add(
        _secondClassController.refreshOverview().catchError((Object _) {}),
      );
    }
    if (_timetableController.snapshot == null) {
      firstWave.add(_timetableController.sync().catchError((Object _) {}));
    }
    if (firstWave.isNotEmpty) {
      await Future.wait<void>(firstWave);
    }

    if (isStale()) return;

    // 第二批：待课表同步完成后再拉取学业与成绩，避免教务入口并发冲突
    if (forceAcademic || _academicController.snapshot == null) {
      await _academicController.refresh().catchError((Object _) {});
    }
  }

  void _scheduleWidgetSync() {
    _widgetSyncTimer?.cancel();
    _widgetSyncTimer = Timer(const Duration(milliseconds: 120), () {
      final String payload = encodeWidgetSyncPayload(
        timetable: _timetableController,
        weather: _weatherController,
        themeConfig: _themeController.config,
        electricity: _electricityController,
      );
      unawaited(NativeBridge.instance.syncWidgets(payload));
    });
  }

  void _persistTheme() {
    unawaited(
      _cache.put('settings', _themeCacheKey, _themeController.config.toJson()),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.autoRefreshWeather) {
      unawaited(_weatherController.refresh());
      _scheduleWidgetSync();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _widgetSyncTimer?.cancel();
    _initialSyncGen++;
    NativeBridge.instance.setRouteHandler(null);
    NativeBridge.instance.setSkinImportHandler(null);
    _authEngine.credential.removeListener(_onCredentialChanged);
    _electricityController.removeListener(_scheduleWidgetSync);
    _timetableController.removeListener(_scheduleWidgetSync);
    _weatherController.removeListener(_scheduleWidgetSync);
    _themeController.removeListener(_scheduleWidgetSync);
    _themeController.removeListener(_persistTheme);
    if (_ownsThemeController) {
      _themeController.dispose();
    }
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _themeController,
      builder: (BuildContext context, _) {
        final PrismThemeConfig cfg = _themeController.config;
        final Color? customSeed = cfg.customSeedArgb != null
            ? Color(cfg.customSeedArgb!)
            : null;
        final PrismThemeSkin skin = PrismSkinRegistry.resolveSkin(cfg);
        return MaterialApp.router(
          title: kAppName,
          debugShowCheckedModeBanner: false,
          routerConfig: _router,
          themeMode: cfg.themeMode,
          theme: PrismTheme.build(
            brightness: Brightness.light,
            seedPreset: cfg.seedPreset,
            colorStyle: cfg.colorStyle,
            pureBlackDark: cfg.pureBlackDark,
            surfaceStyle: cfg.surfaceStyle,
            customSeedColor: customSeed,
            skin: skin,
          ),
          darkTheme: PrismTheme.build(
            brightness: Brightness.dark,
            seedPreset: cfg.seedPreset,
            colorStyle: cfg.colorStyle,
            pureBlackDark: cfg.pureBlackDark,
            surfaceStyle: cfg.surfaceStyle,
            customSeedColor: customSeed,
            skin: skin,
          ),
          builder: (BuildContext context, Widget? child) {
            final Brightness resolved = Theme.of(context).brightness;
            return PrismThemeCrossFade(
              themeKey: '${cfg.visualKey}:${resolved.name}',
              child: child ?? const SizedBox.shrink(),
            );
          },
        );
      },
    );
  }
}
