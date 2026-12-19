import Foundation
import Sentry

enum CrashReporting {
    static let enabledKey = "crashReportsEnabled"

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? OnboardingCoordinator.hasCompleted
    }

    static var hasAnswered: Bool {
        UserDefaults.standard.object(forKey: enabledKey) != nil
    }

    static func answer(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: enabledKey)
        if enabled {
            start()
        } else {
            stop()
        }
    }

    static func start() {
        guard !SentrySDK.isEnabled else { return }
        SentrySDK.start { options in
            options.dsn = "https://f6b7fe82cd8cd8bb11dc0dc38db42255@o4507143648772096.ingest.de.sentry.io/4507143650148432"
            options.debug = false
            options.tracesSampleRate = 0.01
            options.tracePropagationTargets = []

            options.attachScreenshot = true
            options.attachViewHierarchy = true
            options.enableMetricKit = true
            options.swiftAsyncStacktraces = true
            options.enableAppHangTracking = false
            options.enableCaptureFailedRequests = false

            options.beforeBreadcrumb = { crumb in
                for case let (key, text as String) in crumb.data ?? [:] {
                    crumb.setData(value: scrubbed(text), key: key)
                }
                return crumb
            }
            options.beforeSendSpan = { span in
                span.spanDescription = span.spanDescription.map(scrubbed)
                for key in ["url", "http.query"] {
                    if let text = span.data[key] as? String {
                        span.setData(value: scrubbed(text), key: key)
                    }
                }
                return span
            }
            options.beforeSend = { event in
                event.request?.queryString = event.request?.queryString.map(scrubbed)
                event.request?.url = event.request?.url.map(scrubbed)
                return event
            }
        }
    }

    private static func scrubbed(_ text: String) -> String {
        var text = text.replacing(#/\/notifications\/(?!register\b)[^\/?#\s]+/#, with: "/notifications/[id]")
            .replacing(#/\/feedback\/[^\/?#\s]+/#, with: "/feedback/[id]")
        if let key = OpenMeteoCustomer.apiKey {
            text = text.replacingOccurrences(of: key, with: "[redacted]")
        }
        return text
    }

    static func stop() {
        SentrySDK.close()
    }
}
