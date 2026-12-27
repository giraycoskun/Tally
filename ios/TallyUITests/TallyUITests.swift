//
//  TallyUITests.swift
//  TallyUITests
//

import XCTest

final class TallyUITests: XCTestCase {
    
    var app: XCUIApplication!
    
    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launch()
    }
    
    override func tearDownWithError() throws {
        app = nil
    }
    
    // MARK: - Helpers
    
    @MainActor
    private func openAddHabitForm() {
        let addButton = app.buttons["addHabitButton"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 2), "Add Habit button should exist")
        addButton.tap()
        XCTAssertTrue(app.navigationBars["New Habit"].waitForExistence(timeout: 2), "New Habit form should open")
    }
    
    @MainActor
    private func scrollToElement(_ element: XCUIElement, maxSwipes: Int = 8) {
        var swipes = 0
        while !(element.exists && element.isHittable) && swipes < maxSwipes {
            app.swipeUp()
            swipes += 1
        }
    }
    
    @MainActor
    private func openResetConfirmation() {
        app.tabBars.buttons["Settings"].tap()
        let resetButton = app.buttons["resetAllDataButton"]
        scrollToElement(resetButton)
        XCTAssertTrue(resetButton.exists, "Reset All Data button should be reachable after scrolling")
        resetButton.tap()
        XCTAssertTrue(app.alerts["Reset All Data?"].waitForExistence(timeout: 2))
    }
    
    @MainActor
    private func openHabitDetail(named name: String) {
        let habitCard = app.buttons["habitCard-\(name)"]
        XCTAssertTrue(habitCard.waitForExistence(timeout: 2), "Habit card for \(name) should exist")
        let title = habitCard.staticTexts[name]
        XCTAssertTrue(title.waitForExistence(timeout: 2), "Habit card title for \(name) should exist")
        title.tap()
        XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 2), "\(name) detail should open")
    }
    
    // MARK: - Tab Navigation Tests
    
    @MainActor
    func testTabNavigationExists() throws {
        XCTAssertTrue(app.tabBars.buttons["Habits"].exists)
        XCTAssertTrue(app.tabBars.buttons["Stats"].exists)
        XCTAssertTrue(app.tabBars.buttons["Notifications"].exists)
        XCTAssertTrue(app.tabBars.buttons["Settings"].exists)
    }

    @MainActor
    func testNavigateToStatsTab() throws {
        app.tabBars.buttons["Stats"].tap()
        XCTAssertTrue(app.navigationBars["Statistics"].waitForExistence(timeout: 2))
    }

    @MainActor
    func testNavigateToNotificationsTab() throws {
        app.tabBars.buttons["Notifications"].tap()
        XCTAssertTrue(app.navigationBars["Notifications"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["markAllReadButton"].waitForExistence(timeout: 2))
    }

    @MainActor
    func testNavigateToSettingsTab() throws {
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 2))
    }
    
    @MainActor
    func testNavigateBackToHabitsTab() throws {
        app.tabBars.buttons["Settings"].tap()
        app.tabBars.buttons["Habits"].tap()
        XCTAssertTrue(app.navigationBars["Tally"].waitForExistence(timeout: 2))
    }
    
    // MARK: - Add Habit Tests
    
    @MainActor
    func testAddHabitButtonExists() throws {
        XCTAssertTrue(app.buttons["addHabitButton"].waitForExistence(timeout: 2))
    }
    
    @MainActor
    func testAddHabitFormOpens() throws {
        openAddHabitForm()
        
        // Verify form appears
        XCTAssertTrue(app.textFields["Habit name"].exists)
    }
    
    @MainActor
    func testAddHabitFormHasCancelButton() throws {
        openAddHabitForm()
        
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 2))
    }
    
    @MainActor
    func testAddHabitFormHasSaveButton() throws {
        openAddHabitForm()
        
        XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 2))
    }
    
    @MainActor
    func testAddHabitSaveDisabledWhenEmpty() throws {
        openAddHabitForm()
        
        let saveButton = app.buttons["Save"]
        XCTAssertTrue(saveButton.waitForExistence(timeout: 2))
        XCTAssertFalse(saveButton.isEnabled)
    }
    
    @MainActor
    func testAddHabitSaveEnabledAfterTypingName() throws {
        openAddHabitForm()
        
        let textField = app.textFields["Habit name"]
        XCTAssertTrue(textField.waitForExistence(timeout: 2))
        textField.tap()
        textField.typeText("Test Habit")
        
        XCTAssertTrue(app.buttons["Save"].isEnabled)
    }
    
    @MainActor
    func testAddHabitCancelDismissesForm() throws {
        openAddHabitForm()
        
        XCTAssertTrue(app.navigationBars["New Habit"].waitForExistence(timeout: 2))
        app.buttons["Cancel"].tap()
        
        XCTAssertTrue(app.navigationBars["Tally"].waitForExistence(timeout: 2))
    }
    
    @MainActor
    func testCreateNewHabit() throws {
        openAddHabitForm()
        
        let textField = app.textFields["Habit name"]
        XCTAssertTrue(textField.waitForExistence(timeout: 2))
        textField.tap()
        textField.typeText("UI Test Habit")
        
        app.buttons["Save"].tap()
        
        // Verify we're back on habits list
        XCTAssertTrue(app.navigationBars["Tally"].waitForExistence(timeout: 2))
        
        // Verify habit appears in list
        XCTAssertTrue(app.staticTexts["UI Test Habit"].waitForExistence(timeout: 2))
    }
    
    @MainActor
    func testAddHabitFrequencyPicker() throws {
        openAddHabitForm()
        
        XCTAssertTrue(app.buttons["Daily"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["Weekly"].exists)
    }
    
    @MainActor
    func testAddHabitReminderToggle() throws {
        openAddHabitForm()
        
        let toggle = app.switches["Enable Reminders"]
        scrollToElement(toggle)
        XCTAssertTrue(toggle.waitForExistence(timeout: 2))
    }
    
    // MARK: - Settings Tests
    
    @MainActor
    func testSettingsShowsVersion() throws {
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["Version"].waitForExistence(timeout: 2))
    }
    
    @MainActor
    func testSettingsShowsHabitsCount() throws {
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["Habits"].waitForExistence(timeout: 2))
    }
    
    @MainActor
    func testSettingsShowsTotalEntries() throws {
        app.tabBars.buttons["Settings"].tap()
        let totalEntries = app.staticTexts["Total Entries"]
        scrollToElement(totalEntries)
        XCTAssertTrue(totalEntries.waitForExistence(timeout: 2))
    }
    
    @MainActor
    func testSettingsShowsDayBoundaryPicker() throws {
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["Day Starts At"].waitForExistence(timeout: 2))
    }
    
    @MainActor
    func testSettingsShowsNotificationsToggle() throws {
        app.tabBars.buttons["Settings"].tap()
        let toggle = app.switches["Enable Reminders"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 2))
    }

    @MainActor
    func testSettingsOpensNotificationHistory() throws {
        app.tabBars.buttons["Settings"].tap()
        let historyButton = app.buttons["notificationHistoryButton"]
        scrollToElement(historyButton)
        XCTAssertTrue(historyButton.waitForExistence(timeout: 2))
        historyButton.tap()
        XCTAssertTrue(app.navigationBars["Notifications"].waitForExistence(timeout: 2))
    }
    
    @MainActor
    func testSettingsShowsExportButton() throws {
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.buttons["Export as JSON"].waitForExistence(timeout: 2))
    }
    
    @MainActor
    func testSettingsShowsResetButton() throws {
        app.tabBars.buttons["Settings"].tap()
        let resetButton = app.buttons["resetAllDataButton"]
        scrollToElement(resetButton)
        XCTAssertTrue(resetButton.waitForExistence(timeout: 2))
    }
    
    @MainActor
    func testSettingsResetShowsConfirmation() throws {
        openResetConfirmation()
        
        XCTAssertTrue(app.alerts.buttons["Cancel"].exists)
        XCTAssertTrue(app.alerts.buttons["Reset"].exists)
    }
    
    @MainActor
    func testSettingsResetCancelDismissesAlert() throws {
        openResetConfirmation()
        app.alerts.buttons["Cancel"].tap()
        
        XCTAssertFalse(app.alerts["Reset All Data?"].exists)
    }
    
    @MainActor
    func testSettingsThemeColorSection() throws {
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["Theme Color"].waitForExistence(timeout: 2))
    }
    
    // MARK: - Statistics Tests
    
    @MainActor
    func testStatisticsViewLoads() throws {
        app.tabBars.buttons["Stats"].tap()
        XCTAssertTrue(app.navigationBars["Statistics"].waitForExistence(timeout: 2))
    }
    
    // MARK: - Habit Detail Tests
    
    @MainActor
    func testTapHabitOpensDetail() throws {
        // First create a habit
        openAddHabitForm()
        
        let textField = app.textFields["Habit name"]
        XCTAssertTrue(textField.waitForExistence(timeout: 2))
        textField.tap()
        textField.typeText("Detail Test Habit")
        app.buttons["Save"].tap()
        
        // Now tap on the habit to open detail
        XCTAssertTrue(app.navigationBars["Tally"].waitForExistence(timeout: 2))
        openHabitDetail(named: "Detail Test Habit")
    }
    
    // MARK: - Edit Habit Tests
    
    @MainActor
    func testEditHabitFormOpens() throws {
        // First create a habit
        openAddHabitForm()
        
        let textField = app.textFields["Habit name"]
        XCTAssertTrue(textField.waitForExistence(timeout: 2))
        textField.tap()
        textField.typeText("Edit Test Habit")
        app.buttons["Save"].tap()
        
        // Open habit detail
        XCTAssertTrue(app.navigationBars["Tally"].waitForExistence(timeout: 2))
        openHabitDetail(named: "Edit Test Habit")
        
        // Open the actions menu and choose Edit
        let actionsButton = app.buttons["habitActionsButton"]
        XCTAssertTrue(actionsButton.waitForExistence(timeout: 2))
        actionsButton.tap()
        let editButton = app.buttons["Edit"]
        XCTAssertTrue(editButton.waitForExistence(timeout: 2))
        editButton.tap()
        
        // Verify edit form opens
        XCTAssertTrue(app.navigationBars["Edit Habit"].waitForExistence(timeout: 2))
    }
}
