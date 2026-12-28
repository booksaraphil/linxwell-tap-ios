import Foundation

extension L10n {
    /// Texts that are wrong in every `Localizable.strings` since the server's loyalty and feedback rules changed
    /// (28 Dec 2026). The files are generated, so an edit there would be lost; this wins over them and shows English
    /// in every language. Take a line out once the source texts are right and translated.
    static let correctedTexts: [String: String] = [
        // Automatic emails. Never say a reward is on the wallet pass, or that only happy customers are asked for a review.
        "tapMobile.automationDetail.welcome.subtitle": "Sent to new customers who agreed to emails, once the hours you choose have passed.",
        "tapMobile.automationDetail.birthday.subtitle": "Sent a few days before their birthday.",
        "tapMobile.automationDetail.winback.subtitle": "Sent to regulars who haven’t visited for a while.",
        "tapMobile.automationDetail.review.subtitle": "Sent about 2 hours after a customer leaves feedback, whatever rating they gave.",
        "tapMobile.automationDetail.welcome.howItWorks":
            "Their loyalty card is a separate email, sent as soon as they join.\n\n\(rewardRules)\n\n\(sendingRules)",
        "tapMobile.automationDetail.birthday.howItWorks":
            "Sent once a year. While this is on, customers are asked for their birthday when they join or connect to Wi-Fi.\n\n\(rewardRules)\n\n\(sendingRules)",
        "tapMobile.automationDetail.winback.howItWorks":
            "Sent to customers with 2 or more visits, at most once every 90 days each.\n\n\(rewardRules)\n\n\(sendingRules)",
        "tapMobile.automationDetail.review.howItWorks":
            "Reaches customers who gave their email with their feedback and agreed to your emails. Google doesn’t allow asking only happy customers, or giving a reward for a review.\n\nNeeds your Google review link (Profile > Google review & social links).\n\n\(sendingRules)",
        "tapMobile.automationDetail.subjectHint": standardSubject,
        "tapMobile.automationDetail.sendTestHint": "Goes only to your own account email, with “Test:” in the subject. Changes you haven’t saved are included.",

        // Send a reward to a group
        "tapMobile.campaigns.rewardAutoTranslate": "Sent exactly as you type it. Customers show the email when they visit.",
        "tapMobile.campaigns.subjectHint": standardSubject,
        "tapMobile.campaigns.sentNowBody": "Emails go out between 10:00 and 19:00. Outside those hours they wait until 10:00.",

        // Feedback and reviews: everyone sees the Google link
        "tapMobile.feedback.howItWorksModalSubtitle": "Collect honest feedback from customers. It stays private to you, and everyone also gets a link to review you on Google.",
        "tapMobile.feedback.howItWorksStep2Desc": "After sending feedback, every customer sees a link to leave a Google review. Google doesn’t allow showing it only to happy customers.",
        "tapMobile.feedback.howItWorksStep4Desc": putThingsRight,
        "tapMobile.feedback.setupBoostReviewsDesc": "After sending feedback, every customer sees a link to leave a Google review.",
        "tapMobile.profile.makeThingsRightDesc": putThingsRight,
        "tapMobile.reviews.googleCardBody": "After sending feedback, customers can open your Google review page. Their words are copied, ready to paste.",
        "tapMobile.reviews.howItWorksModalSubtitle": "Add your links below and they’ll appear on the Thank you screen after a customer sends feedback.",
        "tapMobile.reviews.howItWorksStep1Title": "Shown After Every Feedback",
        "tapMobile.reviews.howItWorksStep1Desc": "Every customer who sends feedback sees your links on the Thank you screen. Google doesn’t allow showing them only to happy customers.",
        "tapMobile.reviews.howItWorksStep4Title": "Feedback Stays Private",
        "tapMobile.reviews.howItWorksStep4Desc": "What customers write in the feedback form is only shown to you, unless they choose to show it on your page.",
        "tapMobile.reviews.sectionBody": "Add your Google review link so customers can leave a review in one tap. Your other social profiles sit on your landing page too.",
    ]

    private static let rewardRules = "Only customers who agreed to your emails get it. The reward is in the email, and they show it when they visit."
    private static let sendingRules = "Sent 10:00 to 19:00, in English. Each customer gets at most one email from you every 14 days, so one can wait or be skipped."
    private static let standardSubject = "Leave blank to use the standard subject. Your own subject is sent as you type it."
    private static let putThingsRight = "Customers can leave contact details so you can follow up and put things right."
}
