// App Store screenshot run for fastlane snapshot; snapshot() uses timeWaitingForIdle: 0 because the default idle wait always times out.

import XCTest

@MainActor
final class ScreenshotTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        if isPad { XCUIDevice.shared.orientation = .landscapeLeft }
    }

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private func skipOnPad() throws {
        try XCTSkipIf(isPad, "iPhone-only scene")
    }

    private func swipeUp(_ app: XCUIApplication) {
        guard isPad else { return app.swipeUp(velocity: .fast) }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.8))
            .press(forDuration: 0.05,
                   thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.3)),
                   withVelocity: .fast, thenHoldForDuration: 0)
    }

    private func launch(scene: String, extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        setupSnapshot(app)
        app.launchArguments += [
            "-screenshotScene", scene,
            "-hasCompletedOnboarding", scene == "onboarding" ? "NO" : "YES",
        ]
        app.launchArguments += extraArguments
        if isPad && !extraArguments.contains("-oscarRadarLayer") {
            app.launchArguments += ["-oscarRadarLayer", "YES"]
        }
        app.launch()
        return app
    }

    @discardableResult
    private func openSettings(_ app: XCUIApplication) -> XCUIElement {
        waitForNowContent(app)
        let entry = app.descendants(matching: .any)["now.settings"].firstMatch
        for _ in 0..<14 {
            swipeUp(app)
            usleep(350_000)
        }
        XCTAssertTrue(entry.exists, "Settings entry never reached the bottom of the scroll")
        tapFrameCenter(entry, in: app)
        let card = app.descendants(matching: .any)["settings.memberCard"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "Settings sheet never opened")
        return card
    }

    @discardableResult
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication, maxSwipes: Int = 8) -> Bool {
        for _ in 0..<maxSwipes {
            if isSufficientlyVisible(element, in: app) { return true }
            swipeUp(app)
            usleep(400_000)
        }
        let visible = isSufficientlyVisible(element, in: app)
        XCTAssertTrue(visible, "Could not scroll to \(element)")
        return visible
    }

    private func safeArea(of app: XCUIApplication) -> CGRect {
        app.windows.firstMatch.frame.insetBy(dx: 0, dy: 120)
    }

    private func isSufficientlyVisible(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        guard element.exists else { return false }
        let frame = element.frame
        guard !frame.isEmpty else { return false }
        let visible = frame.intersection(safeArea(of: app))
        guard !visible.isNull, !visible.isEmpty else { return false }
        return visible.height >= min(frame.height * 0.9, 120)
            && visible.width >= min(frame.width * 0.9, 120)
    }

    private func tapFrameCenter(_ element: XCUIElement, in app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: element.frame.midX, dy: element.frame.midY))
            .tap()
    }

    private func tapVisible(_ element: XCUIElement, in app: XCUIApplication) {
        let visible = element.frame.intersection(safeArea(of: app))
        let point = visible.isNull || visible.isEmpty
            ? CGPoint(x: element.frame.midX, y: element.frame.midY)
            : CGPoint(x: visible.midX, y: visible.midY)
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: point.x, dy: point.y))
            .tap()
    }

    private func waitForNowContent(_ app: XCUIApplication) {
        XCTAssertTrue(
            app.descendants(matching: .any)["now.daily"].waitForExistence(timeout: 30),
            "Now screen never showed content"
        )
    }

    func test01NowRain() {
        let app = launch(scene: "nowRain")
        waitForNowContent(app)
        sleep(4)
        snapshot("01_now_rain", timeWaitingForIdle: 0)
    }

    func test02Forecast() {
        let app = launch(scene: "nowForecast", extraArguments: isPad ? [
            "-oscarRadarLayer", "<false/>",
            "-cloudLayerActive", "YES",
        ] : [])
        waitForNowContent(app)
        if isPad {
            sleep(4)
            return snapshot("02_forecast", timeWaitingForIdle: 0)
        }
        let hourly = app.descendants(matching: .any)["now.hourly"].firstMatch
        scrollTo(hourly, in: app)
        let targetY: CGFloat = 150
        let window = app.windows.firstMatch.frame
        for _ in 0..<3 {
            let header = hourly.frame
            let delta = header.minY - targetY
            guard abs(delta) > 6 else { break }
            let from = app.coordinate(withNormalizedOffset: CGVector(
                dx: 0.5, dy: header.midY / window.height))
            let to = app.coordinate(withNormalizedOffset: CGVector(
                dx: 0.5, dy: (header.midY - delta) / window.height))
            from.press(forDuration: 0.1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.4)
            usleep(500_000)
        }
        sleep(3)
        snapshot("02_forecast", timeWaitingForIdle: 0)
    }

    func test03MapRadar() {
        let app = launch(scene: "mapRadar", extraArguments: [
            "-autoPresentMap", "YES",
            "-oscarRadarLayer", "YES",
            "-mapInitialZoom", "6.5",
        ])
        _ = app.wait(for: .runningForeground, timeout: 30)
        sleep(7)
        snapshot("03_map_radar", timeWaitingForIdle: 0)
    }

    func test04MapTemp() {
        let app = launch(scene: "mapTemp", extraArguments: [
            "-autoPresentMap", "YES",
            "-oscarRadarLayer", "<false/>",
            "-activeTileLayer", "icon_temp",
            "-showIsobars", "YES",
            "-mapInitialZoom", isPad ? "6.4" : "6",
        ])
        _ = app.wait(for: .runningForeground, timeout: 30)
        sleep(7)
        snapshot("04_map_temp", timeWaitingForIdle: 0)
    }

    func test04bMapWind() throws {
        try skipOnPad()
        let app = launch(scene: "mapWind", extraArguments: [
            "-autoPresentMap", "YES",
            "-oscarRadarLayer", "<false/>",
            "-activeTileLayer", "icon_wind",
            "-mapInitialZoom", "6",
        ])
        _ = app.wait(for: .runningForeground, timeout: 30)
        sleep(7)
        snapshot("90_map_wind", timeWaitingForIdle: 0)
    }

    func test04cMapPressure() throws {
        try skipOnPad()
        let app = launch(scene: "mapPressure", extraArguments: [
            "-autoPresentMap", "YES",
            "-oscarRadarLayer", "<false/>",
            "-activeTileLayer", "icon_pressure",
            "-mapInitialZoom", "6",
        ])
        _ = app.wait(for: .runningForeground, timeout: 30)
        sleep(7)
        snapshot("91_map_pressure", timeWaitingForIdle: 0)
    }

    func test05Ensemble() {
        let app = launch(scene: "ensemble")
        waitForNowContent(app)
        let daily = app.descendants(matching: .any)["now.daily"].firstMatch
        scrollTo(daily, in: app)
        tapVisible(app.buttons["now.daily"].firstMatch, in: app)
        if isPad {
            XCTAssertTrue(
                app.descendants(matching: .any)["ensemble.detail"].waitForExistence(timeout: 10),
                "Ensemble sheet never opened"
            )
        } else {
            let ensemble = app.buttons["hourly.ensemble"].firstMatch
            _ = ensemble.waitForExistence(timeout: 10)
            ensemble.tap()
        }
        sleep(5)
        snapshot("05_ensemble", timeWaitingForIdle: 0)
    }

    func test06AirQuality() {
        let app = launch(scene: "airQuality")
        waitForNowContent(app)
        let anyGauge = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'now.environment.'"))
            .firstMatch
        scrollTo(anyGauge, in: app, maxSwipes: 8)
        let aqiGauge = app.descendants(matching: .any)["now.environment.aqi"].firstMatch
        var stripSwipes = 0
        while !isSufficientlyVisible(aqiGauge, in: app) && stripSwipes < 6 {
            let window = app.windows.firstMatch.frame
            let rowY = anyGauge.frame.midY / window.height
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: rowY))
                .press(forDuration: 0.05,
                       thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: rowY)),
                       withVelocity: .slow, thenHoldForDuration: 0.2)
            stripSwipes += 1
        }
        XCTAssertTrue(isSufficientlyVisible(aqiGauge, in: app), "AQI gauge never entered the viewport")
        tapVisible(aqiGauge, in: app)
        sleep(4)
        snapshot("06_air_quality", timeWaitingForIdle: 0)
    }

    func test07Klima() {
        let app = launch(scene: "climate")
        waitForNowContent(app)
        let climateCard = app.descendants(matching: .any)["now.climate"].firstMatch
        _ = climateCard.waitForExistence(timeout: 10)
        scrollTo(climateCard, in: app, maxSwipes: 12)
        tapVisible(climateCard, in: app)
        sleep(3)
        snapshot("07_klima", timeWaitingForIdle: 0)
    }

    func test08NowClear() throws {
        let app = launch(scene: "nowClear")
        waitForNowContent(app)
        sleep(4)
        snapshot("08_now_clear", timeWaitingForIdle: 0)
    }

    func test09Widgets() throws {
        try skipOnPad()
        let app = launch(scene: "widgets")
        XCTAssertTrue(
            app.descendants(matching: .any)["screenshot.widgetGallery.ready"].waitForExistence(timeout: 30)
        )
        snapshot("09_widgets", timeWaitingForIdle: 0)
    }

    func test20HourlyDetail() {
        let app = launch(scene: "hourlyDetail")
        waitForNowContent(app)
        if isPad {
            let hourly = app.buttons.matching(NSPredicate(
                format: "label BEGINSWITH 'Stündlich' OR label BEGINSWITH 'Hourly'"
            )).firstMatch
            XCTAssertTrue(hourly.waitForExistence(timeout: 10), "Day chart never opened")
            tapVisible(hourly, in: app)
        } else {
            let header = app.descendants(matching: .any)["now.hourly"].firstMatch
            scrollTo(header, in: app)
            app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: app.windows.firstMatch.frame.midX, dy: header.frame.maxY + 80))
                .tap()
        }
        XCTAssertTrue(
            app.descendants(matching: .any)["hourly.detail"].waitForExistence(timeout: 10),
            "Hourly detail sheet never opened"
        )
        sleep(4)
        snapshot("20_hourly_detail", timeWaitingForIdle: 0)
    }

    func test21MapLayers() {
        let app = launch(scene: "mapLayers", extraArguments: [
            "-autoPresentMap", "YES",
            "-oscarRadarLayer", "YES",
            "-mapInitialZoom", "6.5",
        ])
        _ = app.wait(for: .runningForeground, timeout: 30)
        sleep(6)
        app.descendants(matching: .any)["map.layerPicker"].firstMatch.tap()
        sleep(3)
        snapshot("21_map_layers", timeWaitingForIdle: 0)
        guard !isPad else { return }

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.52))
            .press(forDuration: 0.1,
                   thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.05)),
                   withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(2)
        let display = app.descendants(matching: .any)["map.layers.display"].firstMatch
        for _ in 0..<10 where !isSufficientlyVisible(display, in: app) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.8))
                .press(forDuration: 0.05,
                       thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.35)),
                       withVelocity: .slow, thenHoldForDuration: 0.2)
            usleep(400_000)
        }
        XCTAssertTrue(isSufficientlyVisible(display, in: app), "Display toggles never scrolled into view")
        let startY = display.frame.minY
        let targetY: CGFloat = 190
        if startY > targetY {
            let origin = app.coordinate(withNormalizedOffset: .zero)
            origin.withOffset(CGVector(dx: 13, dy: startY + 40))
                .press(forDuration: 0.05,
                       thenDragTo: origin.withOffset(CGVector(dx: 13, dy: targetY + 40)),
                       withVelocity: .slow, thenHoldForDuration: 0.5)
        }
        sleep(2)
        snapshot("22_map_layer_settings", timeWaitingForIdle: 0)
    }

    func test23AlertDetail() throws {
        let app = launch(scene: "nowRain")
        waitForNowContent(app)
        let badge = app.descendants(matching: .any)["now.alert"].firstMatch
        XCTAssertTrue(badge.waitForExistence(timeout: 20), "Alert badge never appeared")
        tapVisible(badge, in: app)
        sleep(3)
        snapshot("23_alert_detail", timeWaitingForIdle: 0)
    }

    func test24Settings() throws {
        let app = launch(scene: "customization")
        openSettings(app)
        sleep(2)
        snapshot("24_settings", timeWaitingForIdle: 0)
    }

    func test25SettingsNotifications() throws {
        let app = launch(scene: "settingsNotifications")
        openSettings(app)
        let alerts = app.descendants(matching: .any)["settings.alerts"].firstMatch
        XCTAssertTrue(alerts.waitForExistence(timeout: 10))
        tapVisible(alerts, in: app)
        XCTAssertTrue(
            app.descendants(matching: .any)["notifications.rainAlerts"].waitForExistence(timeout: 10)
        )
        sleep(2)
        snapshot("25_settings_notifications", timeWaitingForIdle: 0)
    }

    func test26SettingsForecast() throws {
        let app = launch(scene: "settingsForecast")
        openSettings(app)
        let entry = app.descendants(matching: .any)["settings.forecast"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        tapVisible(entry, in: app)
        XCTAssertTrue(
            app.descendants(matching: .any)["forecast.daytimeTemperatures"]
                .waitForExistence(timeout: 10)
        )
        sleep(2)
        snapshot("26_settings_forecast", timeWaitingForIdle: 0)
    }

    func test27MemberCardDock() throws {
        let app = launch(scene: "customization")
        openSettings(app)
        let edit = app.descendants(matching: .any)["settings.memberCard.edit"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 5), "Card edit button missing")
        edit.tap()
        sleep(3)
        snapshot("27_member_card_dock", timeWaitingForIdle: 0)
    }

    func test28Onboarding() throws {
        let steps = [
            (["welcome"], "28_onboarding_welcome"),
            (["tour", "-onboardingTourPage", "forecast"], "29a_onboarding_tour_forecast"),
            (["tour", "-onboardingTourPage", "map"], "29b_onboarding_tour_map"),
            (["tour", "-onboardingTourPage", "ensemble"], "29c_onboarding_tour_ensemble"),
            (["tour", "-onboardingTourPage", "more"], "29d_onboarding_tour_more"),
            (["location"], "30_onboarding_location"),
            (["notifications"], "32_onboarding_notifications"),
            (["crashReports"], "32b_onboarding_crash_reports"),
            (["finale"], "33_onboarding_finale"),
        ]
        for (arguments, name) in steps {
            let app = launch(scene: "onboarding", extraArguments: ["-onboardingStep"] + arguments)
            _ = app.wait(for: .runningForeground, timeout: 30)
            sleep(5)
            snapshot(name, timeWaitingForIdle: 0)
            app.terminate()
        }

        let app = launch(scene: "onboarding", extraArguments: ["-onboardingStep", "manualLocation"])
        _ = app.wait(for: .runningForeground, timeout: 30)
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 15), "Search field never appeared")
        field.tap()
        field.typeText("Le")
        let hit = app.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Leipzig")
        ).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 15), "Geocoder fixtures never rendered")
        sleep(2)
        snapshot("31_onboarding_city", timeWaitingForIdle: 0)
    }

    func test34Places() throws {
        let app = launch(scene: "places")
        waitForNowContent(app)
        if isPad {
            app.buttons.matching(NSPredicate(format: "label IN {'Orte', 'Locations'}")).firstMatch.tap()
        } else {
            app.tabBars.buttons.element(boundBy: 0).tap()
        }
        XCTAssertTrue(
            app.staticTexts["Essen"].waitForExistence(timeout: 30), "Orte list stayed empty"
        )
        sleep(5)
        snapshot("34_places", timeWaitingForIdle: 0)
    }

    private func galleryLaunch(_ scene: String, _ extra: [String] = []) throws -> XCUIApplication {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["OSCAR_GALLERY"] == "1", "Set OSCAR_GALLERY=1")
        continueAfterFailure = true
        return launch(scene: scene, extraArguments: extra)
    }

    private func galleryShot(_ name: String, found: Bool = true) {
        sleep(3)
        snapshot(found ? name : name + "_MISSING", timeWaitingForIdle: 0)
    }

    private func galleryScroll(_ app: XCUIApplication, from: CGFloat = 0.75, to: CGFloat = 0.35, dx: CGFloat = 0.5) {
        app.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: from))
            .press(forDuration: 0.05,
                   thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: to)),
                   withVelocity: .slow, thenHoldForDuration: 0.2)
        usleep(300_000)
    }

    private func galleryReach(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        for attempt in 0..<16 {
            if isSufficientlyVisible(element, in: app) { return true }
            if isPad {
                let dx = element.exists ? element.frame.midX / app.frame.width : (attempt.isMultiple(of: 2) ? 0.25 : 0.8)
                galleryScroll(app, from: 0.8, to: 0.3, dx: dx)
            } else {
                swipeUp(app)
            }
            usleep(400_000)
        }
        return isSufficientlyVisible(element, in: app)
    }

    private func galleryTap(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        guard galleryReach(element, in: app) else { return false }
        tapVisible(element, in: app)
        return true
    }

    private func galleryRow(_ id: String?, _ label: String, in app: XCUIApplication) -> Bool {
        let byLabel = app.descendants(matching: .any).matching(NSPredicate(
            format: "label == %@ OR label BEGINSWITH %@ OR label ENDSWITH %@", label, label + ", ", ", " + label
        )).firstMatch
        let byId = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", id ?? "-")).firstMatch
        for _ in 0..<14 {
            for row in [byId, byLabel] where row.exists && row.isHittable {
                row.tap()
                return true
            }
            galleryScroll(app)
        }
        return false
    }

    private func firstHittable(_ query: XCUIElementQuery, timeout: TimeInterval = 10) -> XCUIElement? {
        _ = query.firstMatch.waitForExistence(timeout: timeout)
        return query.allElementsBoundByIndex.first { $0.isHittable }
    }

    private func openGallerySettings(scene: String) throws -> XCUIApplication {
        let app = try galleryLaunch(scene, ["-autoPresentSheet", "settings", "-autoPresentSettings", "YES"])
        _ = app.descendants(matching: .any)["settings.memberCard"].waitForExistence(timeout: 30)
        sleep(1)
        return app
    }

    private func waitForGalleryNow(_ app: XCUIApplication) {
        _ = app.descendants(matching: .any)["now.daily"].waitForExistence(timeout: 30)
    }

    func testG01SettingsWalker() throws {
        var app = try openGallerySettings(scene: "customization")
        galleryShot("G01_settings_root")
        for _ in 0..<8 { galleryScroll(app, from: 0.8, to: 0.25) }
        galleryShot("G01_settings_root_bottom")

        let pages: [(scene: String, id: String, label: String, shot: String,
                     child: (id: String?, label: String, shot: String)?)] = [
            ("customization", "settings.support", "Oscar unterstützen", "G01_settings_support", nil),
            ("customization", "settings.stats", "Statistik", "G01_settings_stats", nil),
            ("customization", "settings.voucher", "Einlösen", "G01_settings_voucher", nil),
            ("settingsNotifications", "settings.alerts", "Mitteilungen", "G01_settings_alerts", nil),
            ("settingsForecast", "settings.forecast", "Vorhersage", "G01_settings_forecast",
             ("settings.forecastModel", "Wettermodell", "G01_settings_forecastModel")),
            ("customization", "settings.units", "Einheiten", "G01_settings_units", nil),
            ("customization", "settings.permissions", "Berechtigungen", "G01_settings_permissions", nil),
            ("customization", "settings.layout", "Ansicht anpassen", "G01_settings_layout", nil),
            ("customization", "settings.appIcon", "App-Symbol", "G01_settings_appIcon", nil),
            ("customization", "settings.cat", "Oscar", "G01_settings_cat", nil),
            ("customization", "settings.dataSources", "Datenquellen & Lizenzen", "G01_settings_dataSources",
             (nil, "Open-Meteo", "G01_settings_dataSources_openMeteo")),
            ("customization", "settings.memory", "by Philipp Bolte", "G01_settings_memory", nil),
        ]
        for page in pages {
            app = try openGallerySettings(scene: page.scene)
            let opened = galleryRow(page.id, page.label, in: app)
            galleryShot(page.shot, found: opened)
            guard opened, let child = page.child else { continue }
            sleep(1)
            galleryShot(child.shot, found: galleryRow(child.id, child.label, in: app))
        }

        app = try openGallerySettings(scene: "customization")
        let edit = app.descendants(matching: .any)["settings.memberCard.edit"].firstMatch
        let canEdit = edit.waitForExistence(timeout: 5)
        if canEdit { edit.tap() }
        galleryShot("G01_settings_memberCardEditor", found: canEdit)
    }

    func testG02LayoutSheet() throws {
        let app = try galleryLaunch("customization", ["-autoPresentSheet", "layout"])
        let sections = app.buttons["Abschnitte"].firstMatch
        let found = sections.waitForExistence(timeout: 20)
        sleep(2)
        galleryShot("G02_layout_metrics", found: found)
        if found { sections.tap() }
        galleryShot("G02_layout_sections", found: found)
    }

    func testG03SupportSheet() throws {
        let app = try galleryLaunch("customization", ["-autoPresentSheet", "support"])
        let found = app.staticTexts.matching(NSPredicate(
            format: "label IN %@", ["Oscar ist kostenlos", "Danke, dass du Oscar unterstützt."]
        )).firstMatch.waitForExistence(timeout: 20)
        sleep(2)
        galleryShot("G03_support_top", found: found)
        for index in 1...3 {
            galleryScroll(app, from: 0.8, to: 0.25)
            galleryScroll(app, from: 0.8, to: 0.25)
            galleryShot("G03_support_scrolled\(index)", found: found)
        }
    }

    func testG04AlertsSheet() throws {
        let app = try galleryLaunch("nowRain", ["-autoPresentSheet", "alerts"])
        let found = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "l/m²"))
            .firstMatch.waitForExistence(timeout: 20)
        galleryShot("G04_alerts", found: found)
        guard !found else { return }
        let app2 = try galleryLaunch("nowRain")
        waitForGalleryNow(app2)
        let badge = app2.descendants(matching: .any)["now.alert"].firstMatch
        let hasBadge = badge.waitForExistence(timeout: 20)
        if hasBadge { tapVisible(badge, in: app2) }
        sleep(2)
        galleryShot("G04_alerts_viaBadge", found: hasBadge)
    }

    func testG05Ensemble() throws {
        var app = try galleryLaunch("ensemble", ["-autoPresentSheet", "ensemble"])
        var found = app.descendants(matching: .any)["ensemble.detail"].waitForExistence(timeout: 20)
        if !found {
            app = try galleryLaunch("ensemble")
            waitForGalleryNow(app)
            if galleryTap(app.buttons["now.daily"].firstMatch, in: app) {
                let ensemble = app.buttons["hourly.ensemble"].firstMatch
                if ensemble.waitForExistence(timeout: 10) { ensemble.tap() }
            }
            found = app.descendants(matching: .any)["ensemble.detail"].waitForExistence(timeout: 10)
        }
        sleep(4)
        galleryShot("G05_ensemble", found: found)
        let info = firstHittable(app.buttons.matching(NSPredicate(format: "label == %@", "Erklärung")))
        info?.tap()
        galleryShot("G05_ensemble_info", found: info != nil)
    }

    func testG06Places() throws {
        func openPlaces() throws -> XCUIApplication {
            let app = try galleryLaunch("places")
            waitForGalleryNow(app)
            if isPad {
                app.buttons.matching(NSPredicate(format: "label IN {'Orte', 'Locations'}")).firstMatch.tap()
            } else {
                app.tabBars.buttons.element(boundBy: 0).tap()
            }
            _ = app.staticTexts["Essen"].waitForExistence(timeout: 30)
            sleep(3)
            return app
        }

        var app = try openPlaces()
        galleryShot("G06_places")

        let card = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Essen")).firstMatch
        let hasCard = card.exists
        if hasCard { card.press(forDuration: 1.2) }
        galleryShot("G06_places_contextMenu", found: hasCard)
        let edit = app.buttons["Bearbeiten"].firstMatch
        let canEdit = edit.waitForExistence(timeout: 5)
        if canEdit { edit.tap() }
        sleep(2)
        galleryShot("G06_places_edit", found: canEdit)

        app = try openPlaces()
        let add = app.navigationBars.buttons["Ort hinzufügen"].firstMatch
        if add.waitForExistence(timeout: 5) { add.tap() }
        let field = app.searchFields.firstMatch
        if field.waitForExistence(timeout: 5) {
            field.tap()
            field.typeText("Le")
        }
        let hit = app.staticTexts["Leverkusen"].firstMatch
        let hasHit = hit.waitForExistence(timeout: 15)
        galleryShot("G06_places_search", found: hasHit)
        if hasHit { hit.tap() }
        sleep(3)
        galleryShot("G06_places_preview", found: hasHit)

        app = try openPlaces()
        let mapButton = app.navigationBars.buttons["Karte"].firstMatch
        let hasMap = mapButton.waitForExistence(timeout: 5)
        if hasMap { mapButton.tap() }
        sleep(4)
        galleryShot("G06_places_map", found: hasMap)
    }

    func testG07NowScroll() throws {
        let app = try galleryLaunch("nowRain")
        waitForGalleryNow(app)
        sleep(3)
        let bottom = app.descendants(matching: .any)["now.settings"].firstMatch
        for index in 0..<10 {
            galleryShot(String(format: "G07_now_%02d", index))
            if isSufficientlyVisible(bottom, in: app) { break }
            swipeUp(app)
            usleep(400_000)
        }
    }

    func testG08DetailSheets() throws {
        var app = try galleryLaunch("hourlyDetail")
        waitForGalleryNow(app)
        let header = app.descendants(matching: .any)["now.hourly"].firstMatch
        if isPad {
            let link = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Stündlich"))
            if firstHittable(link, timeout: 15) == nil { _ = galleryTap(app.buttons["now.daily"].firstMatch, in: app) }
            firstHittable(link, timeout: 5)?.tap()
        } else if galleryReach(header, in: app) {
            app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: app.windows.firstMatch.frame.midX, dy: header.frame.maxY + 80))
                .tap()
        }
        _ = app.descendants(matching: .any)["hourly.detail"].waitForExistence(timeout: 10)
        galleryShot("G08_hourly", found: app.descendants(matching: .any)["hourly.detail"].exists)

        app = try galleryLaunch("nowRain")
        waitForGalleryNow(app)
        let station = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Leipzig/Holzhausen")).firstMatch
        galleryShot("G08_stations", found: galleryTap(station, in: app))

        app = try galleryLaunch("airQuality")
        waitForGalleryNow(app)
        let gauge = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'now.environment.'")).firstMatch
        galleryShot("G08_environment", found: galleryTap(gauge, in: app))

        app = try galleryLaunch("climate")
        waitForGalleryNow(app)
        let climate = app.descendants(matching: .any)["now.climate"].firstMatch
        galleryShot("G08_climate", found: galleryTap(climate, in: app))
    }

    func testG09Map() throws {
        let app = try galleryLaunch("mapLayers", [
            "-autoPresentMap", "YES",
            "-oscarRadarLayer", "YES",
            "-mapInitialZoom", "6.5",
        ])
        _ = app.wait(for: .runningForeground, timeout: 30)
        sleep(6)
        galleryShot("G09_map")
        let picker = app.descendants(matching: .any)["map.layerPicker"].firstMatch
        let hasPicker = picker.waitForExistence(timeout: 5)
        if hasPicker { picker.tap() }
        galleryShot("G09_map_layers", found: hasPicker)
    }

    func testG10Classic() throws {
        let app = try galleryLaunch("nowRain", ["-classicTheme", "YES"])
        _ = app.wait(for: .runningForeground, timeout: 30)
        sleep(6)
        galleryShot("G10_classic_front")
        let flip = firstHittable(app.buttons.matching(NSPredicate(format: "label == %@", "Orte verwalten")))
        flip?.tap()
        sleep(1)
        galleryShot("G10_classic_back", found: flip != nil)
    }

    private func galleryTab(_ label: String, in app: XCUIApplication) -> Bool {
        let tab = app.segmentedControls.buttons[label].firstMatch
        guard tab.waitForExistence(timeout: 5) else { return false }
        tab.tap()
        return true
    }

    func testG11MemberCardEditor() throws {
        let app = try openGallerySettings(scene: "customization")
        let edit = app.descendants(matching: .any)["settings.memberCard.edit"].firstMatch
        let canEdit = edit.waitForExistence(timeout: 5)
        if canEdit { edit.tap() }
        galleryShot("G11_memberCard_stickers", found: canEdit && app.segmentedControls.firstMatch.waitForExistence(timeout: 10))
        galleryShot("G11_memberCard_style", found: galleryTab("Stil", in: app))
        galleryShot("G11_memberCard_signature", found: galleryTab("Unterschrift", in: app))
        let hasTitles = galleryTab("Titel", in: app)
        galleryShot("G11_memberCard_title", found: hasTitles)
        galleryScroll(app, from: 0.8, to: 0.25, dx: 0.03)
        galleryShot("G11_memberCard_title_scrolled", found: hasTitles)
    }

    func testG12Environment() throws {
        let app = try galleryLaunch("airQuality")
        waitForGalleryNow(app)
        let gauge = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'now.environment.'")).firstMatch
        let opened = galleryTap(gauge, in: app) && app.segmentedControls.firstMatch.waitForExistence(timeout: 10)
        for (label, name) in [("Luftqualität", "aqi"), ("UV-Index", "uv"), ("Pollen", "pollen")] {
            let found = opened && galleryTab(label, in: app)
            galleryShot("G12_environment_\(name)", found: found)
            galleryScroll(app, from: 0.8, to: 0.25, dx: 0.03)
            galleryShot("G12_environment_\(name)_scrolled", found: found)
        }
    }

    func testG13Climate() throws {
        let app = try galleryLaunch("climate")
        waitForGalleryNow(app)
        let climate = app.descendants(matching: .any)["now.climate"].firstMatch
        let found = galleryTap(climate, in: app) && app.navigationBars["Klima"].waitForExistence(timeout: 10)
        galleryShot("G13_climate", found: found)
        galleryScroll(app, from: 0.8, to: 0.25, dx: 0.03)
        galleryShot("G13_climate_scrolled", found: found)
    }

    func testG14Stations() throws {
        let app = try galleryLaunch("nowRain")
        waitForGalleryNow(app)
        let station = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Leipzig/Holzhausen")).firstMatch
        let found = galleryTap(station, in: app) && app.navigationBars["Messstationen"].waitForExistence(timeout: 10)
        galleryShot("G14_stations", found: found)
        let chip = app.buttons.matching(identifier: "stations.chip").element(boundBy: 1)
        let hasChip = found && chip.waitForExistence(timeout: 5)
        if hasChip { chip.tap() }
        galleryShot("G14_stations_second", found: hasChip)
        for index in 1...3 {
            galleryScroll(app, from: 0.8, to: 0.25, dx: 0.03)
            galleryShot("G14_stations_scrolled\(index)", found: found)
        }
    }

    func test80LockNotifications() throws {
        try skipOnPad()
        let app = launch(scene: "lockNotifications")
        _ = app.wait(for: .runningForeground, timeout: 30)
        allowNotificationsIfAsked()
        pressLockButton()
        sleep(22)
        pressLockButton()
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.80)).tap()
        sleep(3)
        snapshot("37_lock_notifications", timeWaitingForIdle: 0)
        unlock()
    }

    func test81LockLiveActivity() throws {
        try skipOnPad()
        let app = launch(scene: "lockLiveActivity")
        _ = app.wait(for: .runningForeground, timeout: 30)
        sleep(6)
        pressLockButton()
        sleep(6)
        pressLockButton()
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.71, dy: 0.81)).tap()
        sleep(4)
        snapshot("38_lock_live_activity", timeWaitingForIdle: 0)
        unlock()
    }

    private var springboard: XCUIApplication {
        XCUIApplication(bundleIdentifier: "com.apple.springboard")
    }

    private func allowNotificationsIfAsked() {
        let allow = springboard.buttons.matching(
            NSPredicate(format: "label IN {'Allow', 'Erlauben', 'İzin Ver'}")
        ).firstMatch
        if allow.waitForExistence(timeout: 8) { allow.tap() }
    }

    private func pressLockButton() {
        let selector = NSSelectorFromString("pressLockButton")
        guard XCUIDevice.shared.responds(to: selector) else {
            XCTFail("pressLockButton is gone — the lock screen scenes need a new door")
            return
        }
        _ = XCUIDevice.shared.perform(selector)
        sleep(3)
    }

    private func unlock() {
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.985))
            .press(
                forDuration: 0.1,
                thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            )
        sleep(2)
    }
}
