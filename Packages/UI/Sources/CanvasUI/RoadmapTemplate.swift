import Geometry
import NodalCore

/// Mẫu "Lộ trình Advanced iOS → Staff iOS Engineer" (12 tháng, trọng tâm kiến trúc và system design).
/// Mỗi khối có mô tả Markdown (bảng, checklist, code, callout): bấm huy hiệu ở góc dưới phải để mở ngăn kéo.
extension TemplateBuilder {
    mutating func iosStaffRoadmap() {
        // Màu theo giai đoạn.
        let tint: [UInt32] = [0xEEF4FF, 0xE9F7EF, 0xFFF6E0, 0xF3ECFF, 0xFFECEC, 0xE6F6F7]
        let milestone: UInt32 = 0xE3F7EA

        // Hàng 1: đích đến, bắt đầu, định hướng dài hạn.
        let start = node(.terminator, "Bắt đầu\nBài tập Money Transfer", at: Point(-1250, -110), size: Size(width: 220, height: 72),
                         body: RoadmapText.starter)
        let goal = node(.terminator, "Advanced iOS → Staff iOS Engineer\n12 tháng · Architecture & System Design",
                        at: Point(0, -560), size: Size(width: 460, height: 84), body: RoadmapText.goal)
        let vision = node(.process, "Định hướng dài hạn\nProduct-minded Staff iOS Architect", at: Point(875, -560),
                          size: Size(width: 300, height: 84), fill: 0xFFF4C2, body: RoadmapText.conclusion)
        edge(goal, vision, line: "straight", dash: "dashed")

        // Hàng 2: ba trụ cột kiến thức.
        let pillars: [(String, String)] = [
            ("Trụ cột 1 · Advanced Swift & iOS Internals", RoadmapText.pillarSwift),
            ("Trụ cột 2 · Software Architecture", RoadmapText.pillarArchitecture),
            ("Trụ cột 3 · Distributed Systems & Mobile", RoadmapText.pillarDistributed),
        ]
        for (k, (title, text)) in pillars.enumerated() {
            let p = node(.process, title, at: Point(Double(k - 1) * 440, -400), size: Size(width: 340, height: 64),
                         fill: 0xFFFFFF, body: text)
            edge(goal, p, arrow: false, dash: "dashed")
        }

        // Hàng 3: sáu giai đoạn, mỗi giai đoạn hai tháng và một sản phẩm bàn giao.
        var previous: ObjectID? = start
        for (k, phase) in RoadmapText.phases.enumerated() {
            let x = Double(k) * 350 - 875
            node(.container, phase.title, at: Point(x, 0), size: Size(width: 320, height: 520), fill: tint[k])
            let a = node(.process, phase.months[0].title, at: Point(x, -110), size: Size(width: 270, height: 84),
                         fill: 0xFFFFFF, body: phase.months[0].text)
            let b = node(.process, phase.months[1].title, at: Point(x, 40), size: Size(width: 270, height: 84),
                         fill: 0xFFFFFF, body: phase.months[1].text)
            let d = node(.data, phase.deliverable.title, at: Point(x, 180), size: Size(width: 270, height: 72),
                         fill: milestone, body: phase.deliverable.text)
            if let previous { edge(previous, a) }
            edge(a, b)
            edge(b, d)
            previous = d
        }

        // Hàng 4: capstone và tài liệu đi kèm.
        let capstone = node(.terminator, "Capstone · Intelligent Financial System", at: Point(700, 420),
                            size: Size(width: 420, height: 72), body: RoadmapText.capstone)
        if let previous { edge(previous, capstone) }
        let extras: [(String, String, UInt32)] = [
            ("Reading list", RoadmapText.reading, 0xFFF4C2),
            ("Weekly Learning Plan · 10 giờ/tuần", RoadmapText.weekly, 0xE3F7EA),
            ("Self-assessment · Staff Engineer", RoadmapText.assessment, 0xEEF4FF),
            ("Ba năng lực cần ưu tiên", RoadmapText.priorities, 0xFFECEC),
        ]
        for (k, (title, text, fill)) in extras.enumerated() {
            node(.note, title, at: Point(Double(k) * 300 - 875, 430), size: Size(width: 260, height: 96), fill: fill, body: text)
        }
    }
}

/// Nội dung Markdown của mẫu lộ trình.
enum RoadmapText {
    struct Item { var title: String; var text: String }
    struct Phase { var title: String; var months: [Item]; var deliverable: Item }

    static let goal = #"""
    # Advanced iOS Developer → Staff iOS Engineer

    **Mục tiêu:** phát triển từ iOS Developer/Senior iOS Engineer theo hướng Staff Engineer, trọng tâm kiến trúc phần mềm, domain modeling, distributed mobile systems và technical leadership.

    **Thời lượng:** 12 tháng · 8–12 giờ/tuần (≈ 400–600 giờ).

    > [!NOTE]
    > Đây là lộ trình xây nền tảng và portfolio kỹ thuật. Đạt Staff thực tế còn phụ thuộc kinh nghiệm dẫn dắt dự án, phạm vi ảnh hưởng và kết quả trong môi trường làm việc.

    ## Năng lực của Staff iOS Engineer

    | Năng lực | Kỳ vọng |
    | --- | --- |
    | System Architecture | Thiết kế hệ thống có thể mở rộng, thay đổi và bảo trì |
    | Technical Depth | Hiểu Swift, runtime, concurrency, OS và performance |
    | Domain & Business Modeling | Chuyển nghiệp vụ phức tạp thành mô hình phần mềm chính xác |
    | Technical Leadership | Định hướng kỹ thuật, review thiết kế, mentoring, giải quyết bất đồng |
    | Organizational Impact | Cải thiện engineering process, ảnh hưởng vượt ra ngoài một team |

    ## Phân biệt các cấp độ

    - **Senior Engineer:** thiết kế và triển khai độc lập một hệ thống hoặc domain phức tạp.
    - **Staff Engineer:** định hướng kiến trúc cho nhiều domain, giải quyết vấn đề liên team, thiết lập engineering standards, dẫn dắt quyết định dài hạn.
    - **Principal Engineer:** phạm vi ảnh hưởng ở cấp tổ chức hoặc nền tảng kỹ thuật.

    > [!TIP]
    > Mục tiêu không phải học thật nhiều framework Apple, mà là năng lực giải quyết vấn đề kỹ thuật có phạm vi và tác động lớn.
    """#

    static let starter = #"""
    # Bài tập khởi động — Design a Money Transfer System

    Trước khi viết UI, thiết kế **domain model**, **state machine** và **business rules** cho chức năng chuyển tiền giữa hai tài khoản.

    ## Năm câu hỏi phải tự trả lời

    - [ ] Mô hình hoá một `Transfer` thế nào?
    - [ ] Transfer có những trạng thái nào?
    - [ ] Điều kiện nào cho phép Transfer được thực hiện?
    - [ ] Làm sao đảm bảo giao dịch không bị thực hiện hai lần?
    - [ ] App bị terminate giữa chừng thì khôi phục trạng thái chính xác thế nào?

    ```swift
    struct Money: Equatable {
        let amount: Decimal
        let currency: Currency
    }

    struct Transfer: Identifiable {
        let id: UUID
        let sourceAccount: AccountID
        let destinationAccount: AccountID
        let amount: Money
        let status: TransferStatus
    }
    ```

    > [!IMPORTANT]
    > **Quy tắc:** không bắt đầu bằng UI. Viết domain model, state machine, invariants, failure scenarios và test cases trước.
    """#

    static let conclusion = #"""
    # Product-minded Staff iOS Architect

    Người hiểu nghiệp vụ, thiết kế hệ thống, nghiên cứu công nghệ, phân tích trade-offs và dẫn dắt các quyết định kỹ thuật quan trọng.

    ## Lộ trình dài hạn

    1. Mobile Developer
    2. Senior iOS Engineer
    3. iOS Tech Lead
    4. Staff Engineer
    5. Principal Engineer

    ## Trục học tập xuyên suốt

    - **Domain Modeling + Software Architecture** làm trọng tâm.
    - **Swift Internals** làm nền tảng.
    - **Distributed Systems** làm chiều sâu.
    - **Technical Leadership** làm năng lực mở rộng phạm vi ảnh hưởng.

    > [!NOTE]
    > 12 tháng là khoảng thời gian xây nền tảng và portfolio, không phải cam kết đạt Staff trong một năm. Cần áp dụng vào dự án nhiều người tham gia và tạo ảnh hưởng vượt ra ngoài một feature.
    """#

    static let pillarSwift = #"""
    # Advanced Swift & iOS Internals

    Hiểu code hoạt động thế nào **bên dưới abstraction**.

    | Chủ đề | Nội dung cần làm chủ |
    | --- | --- |
    | Swift type system | Generics, associated types, opaque types, existential types |
    | Memory | ARC, retain cycle, ownership, copy-on-write |
    | Protocol | Protocol-oriented programming, witness tables |
    | Runtime | Dynamic dispatch, static dispatch, reflection |
    | Concurrency | async/await, Task, Actor, Sendable |
    | Threading | GCD, OperationQueue, synchronization |
    | iOS lifecycle | App/scene lifecycle, background execution |
    | Persistence | SwiftData, Core Data, SQLite, file system |

    ## Bài tập

    - [ ] Tự xây dependency injection container bằng Swift
    - [ ] Thread-safe cache dùng Actor
    - [ ] Repository hỗ trợ async/await và cancellation
    - [ ] Phân tích retain cycle bằng Instruments
    - [ ] Benchmark class, struct và dispatch

    ## Tài liệu

    - [The Swift Programming Language](https://docs.swift.org/swift-book/documentation/the-swift-programming-language/)
    - [Swift Evolution](https://www.swift.org/swift-evolution/)
    - [Apple Developer Documentation](https://developer.apple.com/documentation/)
    - [Advanced Swift — objc.io](https://www.objc.io/books/advanced-swift/)
    """#

    static let pillarArchitecture = #"""
    # Software Architecture

    Từ *"tổ chức code thế nào cho dễ maintain?"* sang *"thiết kế thế nào để hệ thống thay đổi trong nhiều năm mà không phải viết lại toàn bộ?"*

    | Nhóm | Kiến thức |
    | --- | --- |
    | Architectural principles | SOLID, DRY, Separation of Concerns |
    | Architecture styles | Layered, Clean Architecture, Hexagonal |
    | Domain modeling | DDD, Bounded Context, Aggregate |
    | Dependency | Dependency Inversion, DI, Composition Root |
    | Communication | Events, Commands, Notifications |
    | Modularity | Feature modules, shared modules, SPM |
    | Data architecture | Repository, Unit of Work, CQRS |
    | Evolution | Migration, backward compatibility, extensibility |

    > [!WARNING]
    > Không áp dụng Clean Architecture, VIPER hay TCA chỉ vì chúng phổ biến. Hiểu khi nào abstraction có giá trị và khi nào nó chỉ tăng complexity.
    """#

    static let pillarDistributed = #"""
    # Distributed Systems & Mobile Architecture

    Ứng dụng mobile là **một client trong distributed system**.

    - Eventual consistency và strong consistency
    - Idempotency
    - Retry và exponential backoff
    - Conflict resolution
    - Optimistic updates
    - Offline-first architecture
    - Data synchronization
    - Event ordering
    - Network failure handling
    - Cache invalidation
    - API versioning

    > [!CAUTION]
    > Người dùng chuyển tiền nhưng mất kết nối ngay sau khi xác nhận: **không thể retry mù quáng**. Phải biết request đã đến server chưa, transaction đã commit chưa, retry có gây duplicate không, và client khôi phục trạng thái thế nào.
    """#

    static let phases: [Phase] = [
        Phase(
            title: "Phase 1 · Engineering Foundation\nTháng 1–2",
            months: [
                Item(title: "Tháng 1 · Swift Internals", text: #"""
                # Tháng 1 — Swift Internals

                | Tuần | Nội dung | Bài tập |
                | :-: | --- | --- |
                | 1 | Value vs Reference Semantics | Implement custom value type |
                | 2 | ARC, Memory Management | Tìm và sửa retain cycles |
                | 3 | Generics, Protocol, Type System | Xây dựng DI container |
                | 4 | Dispatch, Runtime | Benchmark static vs dynamic dispatch |

                ## Checklist

                - [ ] Tuần 1 · custom value type (copy-on-write)
                - [ ] Tuần 2 · sửa retain cycle bằng Instruments
                - [ ] Tuần 3 · DI container
                - [ ] Tuần 4 · benchmark dispatch

                **Tài liệu chính:** *The Swift Programming Language*; *Advanced Swift* (objc.io).
                """#),
                Item(title: "Tháng 2 · Concurrency & Thread Safety", text: #"""
                # Tháng 2 — Concurrency & Thread Safety

                | Tuần | Nội dung | Bài tập |
                | :-: | --- | --- |
                | 5 | GCD, OperationQueue | Concurrent task queue |
                | 6 | async/await, TaskGroup | Parallel image loader |
                | 7 | Actor, Sendable | Thread-safe cache |
                | 8 | Cancellation, Isolation | Concurrent network manager |

                - [ ] Concurrent task queue
                - [ ] Parallel image loader
                - [ ] Thread-safe cache
                - [ ] Concurrent network manager

                > [!TIP]
                > Học kỹ **Actor Isolation, Sendable, cancellation và data-race safety** thay vì chỉ biết cú pháp async/await.
                """#),
            ],
            deliverable: Item(title: "AdvancedNetworkingKit", text: #"""
            # Deliverable Phase 1 — `AdvancedNetworkingKit`

            Một Swift package độc lập, **không phụ thuộc UIKit/SwiftUI**:

            - [ ] Async HTTP client
            - [ ] Request/Response abstraction
            - [ ] Retry policy
            - [ ] Request cancellation
            - [ ] Thread-safe cache
            - [ ] Dependency injection
            - [ ] Unit tests
            """#)
        ),
        Phase(
            title: "Phase 2 · Architecture & Domain Design\nTháng 3–4",
            months: [
                Item(title: "Tháng 3 · Architecture Fundamentals", text: #"""
                # Tháng 3 — Architecture Fundamentals

                ## Học theo thứ tự

                1. SOLID Principles
                2. Dependency Inversion
                3. Layered Architecture
                4. Clean Architecture
                5. Hexagonal Architecture
                6. Domain-Driven Design
                7. CQRS và Event-driven Architecture

                ## Ba khái niệm trọng tâm

                **A. Dependency Rule** — domain logic không phụ thuộc UI framework hay database implementation.

                **B. Bounded Context** — chia hệ thống thành các miền nghiệp vụ có ranh giới rõ ràng. Ví dụ ngân hàng: Authentication · Account · Transaction · Payment · Notification · User Profile.

                **C. Domain Modeling** — phân biệt Entity, Value Object, Aggregate và Domain Service.

                > [!WARNING]
                > Tránh để mọi thứ phụ thuộc vào một *Global Manager*.

                Tiếp tục mô hình hoá: số dư khả dụng, giới hạn chuyển tiền, phí giao dịch, trạng thái giao dịch.
                """#),
                Item(title: "Tháng 4 · Architecture Decision Making", text: #"""
                # Tháng 4 — Architecture Decision Making

                ## Luyện khả năng giải thích

                - Vì sao chọn MVVM thay vì VIPER?
                - Khi nào nên dùng TCA?
                - Khi nào nên tách module?
                - Có nên dùng protocol cho mọi dependency?
                - Khi nào abstraction làm hệ thống phức tạp hơn?
                - Khi nào dùng event-driven communication?
                - Khi nào giữ monolith thay vì modularize?

                ## Mẫu ADR

                ```markdown
                # ADR-001: Feature Module Architecture

                ## Context
                Current application has tightly coupled features.

                ## Problem
                Changes in one feature affect other modules.

                ## Decision
                Adopt feature-based modular architecture.

                ## Alternatives
                - Layer-based modules
                - Feature-based modules
                - Hybrid architecture

                ## Consequences
                Positive: better isolation, independent testing
                Negative: more build configuration, dependency complexity
                ```
                """#),
            ],
            deliverable: Item(title: "Domain model + 5 ADR", text: #"""
            # Deliverable Phase 2

            - [ ] Architecture diagram
            - [ ] Domain model
            - [ ] Dependency graph
            - [ ] Ít nhất 5 ADR
            - [ ] Unit tests cho domain layer
            - [ ] Tài liệu giải thích architectural trade-offs
            """#)
        ),
        Phase(
            title: "Phase 3 · Modular & Platform Architecture\nTháng 5–6",
            months: [
                Item(title: "Tháng 5 · Modularization", text: #"""
                # Tháng 5 — Modularization

                - Swift Package Manager
                - Static vs Dynamic Framework
                - Feature-based modules
                - Shared infrastructure
                - Dependency graph
                - Build performance
                - Module interface design
                - API stability

                ## Cấu trúc tham khảo

                ```text
                Application
                ├── App
                ├── Core
                │   ├── Networking
                │   ├── Persistence
                │   ├── Logging
                │   ├── Analytics
                │   └── DesignSystem
                ├── Domain
                │   ├── Account
                │   ├── Payment
                │   └── Transaction
                ├── Features
                │   ├── Authentication
                │   ├── Dashboard
                │   ├── Transfer
                │   └── History
                └── Shared
                    ├── UIComponents
                    └── Utilities
                ```

                > [!NOTE]
                > Cấu trúc tham khảo, không bắt buộc. Thiết kế dependency graph để **không có vòng phụ thuộc**.
                """#),
                Item(title: "Tháng 6 · Application Platform", text: #"""
                # Tháng 6 — Application Platform

                Staff Engineer xây **platform** giúp developer khác phát triển nhanh và nhất quán.

                - Design System
                - Navigation infrastructure
                - Feature flags
                - Analytics infrastructure
                - Logging, error handling
                - Configuration management
                - Dependency injection at scale
                - CI/CD và build automation

                ## Bài tập: `FeatureTemplate`

                - [ ] View
                - [ ] ViewModel hoặc State container
                - [ ] Domain use case
                - [ ] Repository interface
                - [ ] Unit tests
                - [ ] Dependency registration

                > [!TIP]
                > Kiểm tra: developer khác có tạo được feature mới **mà không cần hiểu toàn bộ hệ thống** không?
                """#),
            ],
            deliverable: Item(title: "App 5 feature module + CI", text: #"""
            # Deliverable Phase 3

            Một modular iOS application:

            - [ ] Ít nhất 5 feature modules
            - [ ] Dependency rules được kiểm tra tự động
            - [ ] CI build cơ bản
            """#)
        ),
        Phase(
            title: "Phase 4 · Distributed Mobile Systems\nTháng 7–8",
            months: [
                Item(title: "Tháng 7 · Offline-first Architecture", text: #"""
                # Tháng 7 — Offline-first Architecture

                - Local-first data architecture
                - Repository synchronization
                - Local database, background synchronization
                - Optimistic updates
                - Conflict resolution, data consistency
                - Network state management

                ## Synchronization engine

                ```text
                Presentation Layer   (UI State / User Actions)
                        │
                Domain Layer         (Use Cases / Business Rules)
                        │
                Synchronization Engine (Queue / Retry / Conflict Resolution)
                      ╱      ╲
                Local Storage   Remote API
                ```

                ## Câu hỏi bắt buộc

                - [ ] Local ghi thành công nhưng server thất bại?
                - [ ] Hai thiết bị sửa cùng một record?
                - [ ] Request timeout nhưng server đã xử lý?
                - [ ] App bị kill khi đang synchronization?
                - [ ] Server thay đổi schema?
                """#),
                Item(title: "Tháng 8 · Distributed Systems & Resilience", text: #"""
                # Tháng 8 — Distributed Systems & Resilience

                | Topic | Bài tập |
                | --- | --- |
                | Idempotency | Chống duplicate transaction |
                | Retry & Backoff | Xây dựng retry engine |
                | Event ordering | Sắp xếp transaction events |
                | Conflict resolution | Xử lý dữ liệu từ nhiều thiết bị |
                | Consistency | Thiết kế local/remote consistency |
                | API evolution | Hỗ trợ backward compatibility |
                | Failure recovery | Khôi phục sau crash |

                **Tài liệu trọng tâm:** [Designing Data-Intensive Applications — Martin Kleppmann](https://dataintensive.net/)
                """#),
            ],
            deliverable: Item(title: "Offline-first transactions", text: #"""
            # Deliverable Phase 4 — Offline-first transaction system

            - [ ] Hoạt động khi không có Internet
            - [ ] Đồng bộ khi có kết nối trở lại
            - [ ] Phục hồi sau khi app bị terminate
            - [ ] Không tạo giao dịch trùng lặp
            - [ ] Giải quyết xung đột theo quy tắc đã định
            """#)
        ),
        Phase(
            title: "Phase 5 · Production Engineering\nTháng 9–10",
            months: [
                Item(title: "Tháng 9 · Performance & Observability", text: #"""
                # Tháng 9 — Performance & Observability

                Instruments · Time Profiler · Allocations · Leaks · MetricKit · Crash reporting · Structured logging · Distributed tracing · App launch time · Memory pressure · Battery efficiency

                ## Bài tập

                1. Tạo app có 10.000 transaction records
                2. Đo thời gian tải dữ liệu
                3. Phân tích memory usage
                4. Tìm bottleneck khi scroll
                5. Cải thiện performance
                6. Viết performance report trước/sau tối ưu
                """#),
                Item(title: "Tháng 10 · Testing, Reliability & Security", text: #"""
                # Tháng 10 — Testing, Reliability & Security

                | Testing | Security |
                | --- | --- |
                | Unit, Integration, UI | Keychain |
                | Contract, Dependency | Authentication flows |
                | Property-based | Secure data storage |
                | Fault injection | Threat modeling |

                ## Mô phỏng

                - [ ] Network timeout
                - [ ] Duplicate requests
                - [ ] Concurrent updates
                - [ ] Database failure
                - [ ] Token expiration
                - [ ] Unexpected server response
                """#),
            ],
            deliverable: Item(title: "Production-readiness report", text: #"""
            # Deliverable Phase 5 — Production-readiness report

            - [ ] Performance benchmarks
            - [ ] Test coverage
            - [ ] Reliability risks
            - [ ] Security threat model
            - [ ] Kế hoạch khắc phục
            """#)
        ),
        Phase(
            title: "Phase 6 · Staff-level Engineering\nTháng 11–12",
            months: [
                Item(title: "Tháng 11 · Technical Leadership", text: #"""
                # Tháng 11 — Technical Leadership

                ## 1. Technical Strategy
                - Xác định vấn đề kỹ thuật quan trọng
                - Phân biệt triệu chứng và nguyên nhân
                - Đề xuất kiến trúc mục tiêu
                - Lập roadmap kỹ thuật, quản lý technical debt

                ## 2. Technical Communication
                - Viết technical RFC
                - Trình bày architecture proposal
                - Quyết định dựa trên trade-offs, xây dựng consensus
                - Review design của người khác

                ## 3. Engineering Influence
                - Mentoring, code review standards
                - Architecture review, engineering guidelines
                - Cross-team collaboration
                """#),
                Item(title: "Tháng 12 · Architecture Capstone", text: #"""
                # Tháng 12 — Architecture Capstone

                Tổng hợp kiến thức vào một hệ thống hoàn chỉnh: ứng dụng **quản lý tài chính cá nhân** hoặc **banking**.

                > [!IMPORTANT]
                > Mục tiêu không chỉ là UI đẹp mà là **chứng minh khả năng thiết kế và bảo vệ kiến trúc**.
                """#),
            ],
            deliverable: Item(title: "RFC + bảo vệ kiến trúc", text: #"""
            # Deliverable Phase 6

            - [ ] Technical RFC cho kiến trúc capstone
            - [ ] Architecture review với người khác
            - [ ] Trình bày và bảo vệ trade-offs
            """#)
        ),
    ]

    static let capstone = #"""
    # Capstone — Intelligent Financial System

    Kết hợp iOS architecture, domain modeling, distributed systems và intelligent systems.

    ## Business requirements

    - [ ] Authentication và account management
    - [ ] Quản lý nhiều tài khoản
    - [ ] Transaction management
    - [ ] Chuyển tiền giữa các tài khoản
    - [ ] Offline-first transaction
    - [ ] Real-time balance updates
    - [ ] Financial analytics
    - [ ] Intelligent spending insights

    ## Kiến trúc tham khảo

    ```text
    FinancialIntelligenceSystem
    ├── App            AppDelegate · SceneDelegate · CompositionRoot
    ├── Platform       Networking · Persistence · Synchronization
    │                  Authentication · Observability · DesignSystem
    ├── Domain         Account · Transaction · Transfer · FinancialInsights
    ├── Features       Dashboard · Accounts · Transactions · Transfer · Analytics
    └── Infrastructure API · Database · Cache · AnalyticsEngine
    ```

    ## Tự quyết định

    - Module nào được phép phụ thuộc module nào?
    - Domain có được biết database không?
    - Feature giao tiếp với nhau bằng cách nào? Event hay direct dependency?
    - Shared module nào thực sự cần thiết?
    - Đổi một feature mà không ảnh hưởng toàn bộ app?

    ## Scenarios bắt buộc

    | Scenario | Yêu cầu |
    | --- | --- |
    | Double transaction | Không xử lý trùng giao dịch |
    | Offline transaction | Đồng bộ an toàn |
    | Concurrent requests | Bảo vệ dữ liệu |
    | Multiple devices | Conflict resolution |
    | API changes | Backward compatibility |
    | Large dataset | Performance optimization |
    | App termination | Recovery |
    | AI insights | Tách intelligence khỏi core domain |

    > [!TIP]
    > Bắt đầu AI bằng `FinancialInsightsEngine`. Core transaction domain phải hoạt động độc lập với AI service.

    ## Deliverables

    - [ ] System Architecture Diagram
    - [ ] C4 Model (system, container, component)
    - [ ] Domain Model
    - [ ] Dependency Graph
    - [ ] 10 Architecture Decision Records
    - [ ] Technical RFC
    - [ ] Testing Strategy
    - [ ] Performance Report
    - [ ] Threat Model
    - [ ] Migration Plan
    """#

    static let reading = #"""
    # Reading List

    Chọn **một cuốn chính** cho mỗi giai đoạn và áp dụng ngay vào project.

    | # | Sách | Trọng tâm |
    | :-: | --- | --- |
    | 1 | Advanced Swift — Eidhof, Begemann | Swift internals, type system, performance |
    | 2 | A Philosophy of Software Design — Ousterhout | Abstraction, complexity, modularity |
    | 3 | Clean Architecture — Robert C. Martin | Dependency Rule, boundaries |
    | 4 | Domain-Driven Design — Eric Evans | Domain modeling, bounded context |
    | 5 | Designing Data-Intensive Applications — Kleppmann | Distributed systems, consistency |
    | 6 | Staff Engineer — Will Larson | Staff archetypes, leadership |
    | 7 | The Staff Engineer's Path — Tanya Reilly | Staff+ mindset, organizational influence |

    - [ ] Advanced Swift
    - [ ] A Philosophy of Software Design
    - [ ] Clean Architecture
    - [ ] Domain-Driven Design
    - [ ] Designing Data-Intensive Applications
    - [ ] Staff Engineer
    - [ ] The Staff Engineer's Path

    > [!IMPORTANT]
    > Đọc kỹ nhất: **A Philosophy of Software Design** và **Designing Data-Intensive Applications**.

    [staffeng.com/book](https://staffeng.com/book/) · [dataintensive.net](https://dataintensive.net/)
    """#

    static let weekly = #"""
    # Weekly Learning Plan — 10 giờ/tuần

    | Hoạt động | Thời lượng |
    | --- | :-: |
    | Technical reading | 2 giờ |
    | Deep technical practice | 3 giờ |
    | Capstone development | 3 giờ |
    | Technical writing & review | 2 giờ |
    | **Tổng** | **10 giờ** |

    ## Tuần mẫu

    - [ ] Buổi 1 · Đọc tài liệu, ghi chú kiến thức
    - [ ] Buổi 2 · Implement một technical concept
    - [ ] Buổi 3 · Xây dựng capstone
    - [ ] Buổi 4 · Tiếp tục capstone và testing
    - [ ] Buổi 5 · Viết ADR, review và retrospective

    > [!TIP]
    > Không cần học mỗi ngày. **Duy trì đều đặn** quan trọng hơn học quá sức.
    """#

    static let assessment = #"""
    # Staff Engineer Self-assessment

    Thang 1–5: **1** Beginner · **2** Developing · **3** Proficient · **4** Advanced · **5** Expert / Influential.

    | Tiêu chí | Tháng 0 | Tháng 6 | Tháng 12 |
    | --- | :-: | :-: | :-: |
    | Swift & iOS Internals | | | |
    | Architecture Design | | | |
    | Domain Modeling | | | |
    | System Design | | | |
    | Technical Decision Making | | | |
    | Production Engineering | | | |
    | Technical Leadership | | | |
    | Organizational Impact | | | |
    | **Tổng (/40)** | | | |

    > [!NOTE]
    > Chỉ dùng theo dõi tiến bộ cá nhân. Technical Leadership và Organizational Impact không chứng minh đầy đủ bằng project cá nhân: cần dẫn dắt dự án thật, thuyết phục stakeholder, mentoring và cải thiện đo lường được.
    """#

    static let priorities = #"""
    # Ba năng lực cần ưu tiên

    1. **Domain Modeling & Business Logic** — phân tích nghiệp vụ, state machine, transaction lifecycle, business invariants, failure cases.
    2. **System Architecture & Design** — boundaries, dependency, modularization, architecture evolution.
    3. **Technical Leadership** — viết RFC, ADR, đưa ra quyết định và tạo ảnh hưởng lên team.
    """#
}
