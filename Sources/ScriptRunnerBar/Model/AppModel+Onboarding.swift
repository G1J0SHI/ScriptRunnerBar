import Foundation

extension AppModel {
    func showOnboardingIfFirstLaunch() {
        isShowingOnboarding = !hasCompletedOnboarding
    }

    func showOnboarding() {
        isShowingOnboarding = true
        if !isMainWindowOpen { SystemActions.showMainWindow() } // the sheet belongs to the window
    }

    func dismissOnboarding() {
        isShowingOnboarding = false
    }

    /// However the setup was closed (Done, or Esc), it counts as seen.
    func onboardingDismissed() {
        hasCompletedOnboarding = true
    }
}
