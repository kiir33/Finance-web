// Stimulus controllers index
import { application } from "./application"

// Import and register controllers
import SidebarController from "./sidebar_controller"
import AuthFormController from "./auth_form_controller"
import MemberAccountSelectorController from "./member_account_selector_controller"
import OfflineIndicatorController from "./offline_indicator_controller"
application.register("sidebar", SidebarController)
application.register("auth-form", AuthFormController)
application.register("member-account-selector", MemberAccountSelectorController)
application.register("offline-indicator", OfflineIndicatorController)
