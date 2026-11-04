import Foundation

/// Permission keys — mirrors ALL_PERMISSIONS from use-permissions.ts.
enum Permission: String, CaseIterable {
    // General
    case viewBookings = "view_bookings"
    case manageVenue = "manage_venue"
    case viewFinance = "view_finance"
    case viewSalesReport = "view_sales_report"
    case refundTransactions = "refund_transactions"
    case voidPayments = "void_payments"
    case editServicePrices = "edit_service_prices"
    case managePos = "manage_pos"
    // Menu
    case viewMenu = "view_menu"
    case editMenu = "edit_menu"
    // Clients & marketing
    case viewClientList = "view_client_list"
    case viewEditClientContacts = "view_edit_client_contacts"
    case viewClientNotes = "view_client_notes"
    case exportClientData = "export_client_data"
    case accessMarketing = "access_marketing"
    case sendSms = "send_sms"
    // Calendar
    case viewOwnCalendar = "view_own_calendar"
    case manageOwnCalendar = "manage_own_calendar"
    case viewOthersCalendars = "view_others_calendars"
    case manageOthersCalendars = "manage_others_calendars"
    case deleteAppointments = "delete_appointments"
    case overrideBookingRestrictions = "override_booking_restrictions"
    // Team
    case addTeamMembers = "add_team_members"
    case changePermissions = "change_permissions"
    // Operations
    case accessAiReceptionist = "access_ai_receptionist"
    case manageDeposits = "manage_deposits"
    case manageWaitlist = "manage_waitlist"
    case viewReportsOwnOnly = "view_reports_own_only"
    // Rota
    case manageRota = "manage_rota"
    // Loyalty
    case manageLoyalty = "manage_loyalty"
}

/// Access level presets — mirrors ACCESS_LEVEL_PRESETS from use-permissions.ts.
enum AccessLevelPreset {
    static let basic: Set<Permission> = [.viewOwnCalendar]

    static let individual: Set<Permission> = [
        .viewOwnCalendar, .manageOwnCalendar, .deleteAppointments,
    ]

    static let reception: Set<Permission> = [
        .viewOwnCalendar, .viewBookings, .manageVenue, .refundTransactions,
        .editServicePrices, .managePos, .viewMenu, .editMenu,
        .viewClientList, .viewEditClientContacts, .accessMarketing,
        .manageOwnCalendar, .viewOthersCalendars, .manageOthersCalendars,
        .deleteAppointments, .addTeamMembers, .manageLoyalty,
    ]

    static let taxAuditor: Set<Permission> = [
        .viewOwnCalendar, .viewFinance, .managePos,
    ]

    static let owner: Set<Permission> = Set(Permission.allCases)

    static func preset(for level: String) -> Set<Permission> {
        switch level {
        case "basic": return basic
        case "individual": return individual
        case "reception": return reception
        case "tax_auditor": return taxAuditor
        case "owner": return owner
        default: return []
        }
    }
}
