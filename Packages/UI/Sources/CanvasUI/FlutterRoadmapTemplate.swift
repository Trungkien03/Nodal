import Geometry
import NodalCore

/// Mẫu "Lộ trình React Native → Flutter Engineer" (16 tuần). Giai đoạn có số chủ đề khác nhau,
/// nên cột tự cao theo số khối; mỗi khối có mô tả Markdown mở trong ngăn kéo bên phải.
extension TemplateBuilder {
    mutating func flutterRoadmap() {
        let tint: [UInt32] = [0xE8F4FD, 0xEEF4FF, 0xE9F7EF, 0xFFF6E0, 0xFFECEC, 0xF3ECFF]
        let milestone: UInt32 = 0xE3F7EA
        let phases = FlutterRoadmapText.phases
        let rowStep = 130.0
        let top = -260.0
        let rows = phases.map { $0.topics.count + 1 }.max() ?? 3
        let columnHeight = Double(rows) * rowStep + 90

        // Hàng trên: mục tiêu và định hướng cuối cùng.
        let goal = node(.terminator, "React Native → Flutter Engineer\n16 tuần · Dart, rendering, native, kiến trúc",
                        at: Point(0, top - 170), size: Size(width: 480, height: 84), body: FlutterRoadmapText.goal)
        let vision = node(.process, "Định hướng cuối cùng\nCross-platform Engineer có chiều sâu native",
                          at: Point(875, top - 170), size: Size(width: 320, height: 84), fill: 0xFFF4C2,
                          body: FlutterRoadmapText.vision)
        edge(goal, vision, line: "straight", dash: "dashed")

        // Bản đồ kiến thức RN → Flutter: điểm xuất phát, bên trái giai đoạn 1.
        let start = node(.terminator, "Bắt đầu\nBản đồ React Native → Flutter", at: Point(-1250, top + 110),
                         size: Size(width: 230, height: 72), body: FlutterRoadmapText.mapping)
        let skip = node(.note, "Không cần học lại từ React Native", at: Point(-1250, top + 300), size: Size(width: 230, height: 96),
                        fill: 0xFFFFFF, body: FlutterRoadmapText.skip)
        edge(start, skip, arrow: false, dash: "dashed")

        // Sáu giai đoạn.
        var previous: ObjectID? = start
        for (k, phase) in phases.enumerated() {
            let x = Double(k) * 350 - 875
            node(.container, phase.title, at: Point(x, top + columnHeight / 2), size: Size(width: 320, height: columnHeight),
                 fill: tint[k])
            var chain: [ObjectID] = []
            for (r, topic) in phase.topics.enumerated() {
                chain.append(node(.process, topic.title, at: Point(x, top + 110 + Double(r) * rowStep),
                                  size: Size(width: 270, height: 84), fill: 0xFFFFFF, body: topic.text))
            }
            chain.append(node(.data, phase.deliverable.title, at: Point(x, top + 110 + Double(phase.topics.count) * rowStep),
                              size: Size(width: 270, height: 72), fill: milestone, body: phase.deliverable.text))
            if let previous, let first = chain.first { edge(previous, first) }
            for (a, b) in zip(chain, chain.dropFirst()) { edge(a, b) }
            previous = chain.last
        }

        // Hàng dưới: tài liệu, kế hoạch tuần, checklist năng lực.
        let bottom = top + columnHeight + 110
        let extras: [(String, String, UInt32)] = [
            ("Tài liệu nên ưu tiên", FlutterRoadmapText.resources, 0xFFF4C2),
            ("Kế hoạch học · 9 giờ/tuần", FlutterRoadmapText.weekly, 0xE3F7EA),
            ("Flutter competency checklist · 17 mục", FlutterRoadmapText.competency, 0xEEF4FF),
        ]
        for (k, (title, text, fill)) in extras.enumerated() {
            node(.note, title, at: Point(Double(k) * 300 - 875, bottom), size: Size(width: 260, height: 96), fill: fill, body: text)
        }
        if let previous {
            let result = node(.terminator, "Kết quả sau 16 tuần", at: Point(700, bottom),
                              size: Size(width: 360, height: 72), body: FlutterRoadmapText.outcome)
            edge(previous, result)
        }
    }
}

/// Nội dung Markdown của mẫu lộ trình Flutter.
enum FlutterRoadmapText {
    struct Item { var title: String; var text: String }
    struct Phase { var title: String; var topics: [Item]; var deliverable: Item }

    static let goal = #"""
    # React Native Developer → Flutter Engineer

    Không học Flutter theo lộ trình của người mới học mobile. Bạn đã có:

    - Mobile application lifecycle
    - Component-based UI
    - State management, navigation
    - REST API và networking
    - Native iOS concepts
    - Application architecture
    - Một phần performance và native integration

    > [!IMPORTANT]
    > **Mục tiêu:** Flutter Engineer hiểu sâu **Dart, Flutter rendering engine, platform integration và software architecture**. Hiểu Flutter làm gì khác React Native, vì sao, và khi nào nên dùng nó.

    ## Sáu giai đoạn · 16 tuần · 8–10 giờ/tuần

    | Phase | Tuần | Trọng tâm |
    | :-: | :-: | --- |
    | 1 | 1–2 | Dart, type system, async, isolates |
    | 2 | 3–5 | Widget/Element/RenderObject, constraints, rendering |
    | 3 | 6–8 | BLoC, Riverpod, Clean Architecture, DI |
    | 4 | 9–11 | Platform Channels, Swift/Kotlin, FFI, profiling |
    | 5 | 12–14 | Offline-first, testing, CI/CD, security |
    | 6 | 15–16 | Capstone production-oriented |
    """#

    static let mapping = #"""
    # Bản đồ kiến thức React Native → Flutter

    | React Native | Flutter tương ứng |
    | --- | --- |
    | JavaScript / TypeScript | Dart |
    | React Components | Widgets |
    | JSX | Dart Widget Tree |
    | Hooks | StatefulWidget / State management |
    | React Context | InheritedWidget / Providers |
    | React Navigation | Navigator / Router |
    | Native Modules | Platform Channels / FFI |
    | Hermes / JSI | Dart Runtime / Flutter Engine |
    | Yoga Layout | Flutter Box Constraints |
    | FlatList | ListView / SliverList |
    | Reanimated | AnimationController / Implicit Animation |
    | Metro Bundler | Flutter Build System |

    > [!WARNING]
    > Đây là mapping **để định hướng**, không phải công nghệ tương đương hoàn toàn.

    - React Native dùng **Yoga** tính layout; Flutter có **constraint-based layout** riêng.
    - React Native giao tiếp native qua **JSI, TurboModules** hoặc native modules; Flutter dùng **Platform Channels** hoặc **FFI**.

    Hiểu những khác biệt này, bạn sẽ học Flutter nhanh hơn rất nhiều.
    """#

    static let skip = #"""
    # Những gì không cần học lại

    | Kiến thức | Cách tiếp cận |
    | --- | --- |
    | Component-based thinking | Chuyển sang Widget composition |
    | State management concepts | Học cách Flutter triển khai |
    | Navigation concepts | Học Navigator và Router |
    | REST API | Tập trung vào Dart implementation |
    | Offline-first | Giữ nguyên tư duy hệ thống |
    | App lifecycle | So sánh Flutter với native lifecycle |
    | Mobile security | Bổ sung Flutter integration |
    | Testing concepts | Học Flutter testing tools |

    > [!TIP]
    > Đừng dành quá nhiều thời gian học lại những gì đã thành thạo.
    """#

    static let phases: [Phase] = [
        Phase(
            title: "Phase 1 · Dart & Language\nTuần 1–2",
            topics: [
                Item(title: "Dart vs TypeScript · Future & Stream", text: #"""
                # Dart — tập trung vào khác biệt so với TypeScript

                | Chủ đề | Nội dung |
                | --- | --- |
                | Type System | Static typing, sound null safety |
                | OOP | Classes, mixins, inheritance |
                | Functional | Extension methods, higher-order functions |
                | Generics | Generic constraints, variance concepts |
                | Async | Future, Stream, async/await |
                | Error handling | Exceptions, sealed classes |
                | Concurrency | Isolates, event loop |
                | Memory | Garbage collection, object lifecycle |

                ## Future và Promise

                ```dart
                Future<User> fetchUser() async {
                  final response = await api.get('/user');
                  return User.fromJson(response.data);
                }
                ```

                ## Stream — học kỹ

                ```dart
                Stream<int> counter() async* {
                  for (var i = 0; i < 5; i++) {
                    yield i;
                    await Future.delayed(const Duration(seconds: 1));
                  }
                }
                ```

                - [ ] StreamController
                - [ ] Broadcast vs single-subscription
                - [ ] Stream transformations
                - [ ] StreamSubscription
                - [ ] Cancellation
                """#),
                Item(title: "Isolates & Concurrency", text: #"""
                # Isolates

                React Native có JavaScript runtime riêng; Dart có **Isolate** với bộ nhớ và event loop độc lập.

                - [ ] Main isolate
                - [ ] Background isolates
                - [ ] `SendPort` / `ReceivePort`
                - [ ] `Isolate.run`
                - [ ] `compute()`
                - [ ] Message passing

                **Tài liệu:** Dart Language Tour, Dart Concurrency.
                """#),
            ],
            deliverable: Item(title: "Bài tập Dart", text: #"""
            # Bài tập Phase 1

            - [ ] HTTP client bằng Dart
            - [ ] Caching service
            - [ ] Xử lý nhiều API requests đồng thời
            - [ ] Stream-based event manager
            - [ ] Parse JSON nặng bằng background isolate
            """#)
        ),
        Phase(
            title: "Phase 2 · Framework & Rendering\nTuần 3–5",
            topics: [
                Item(title: "Widget · Element · RenderObject", text: #"""
                # Widget, Element và RenderObject

                > [!IMPORTANT]
                > Phần nên đầu tư nhiều thời gian nhất. Chỉ biết Widget, BuildContext và setState là mới **dùng** Flutter, chưa **hiểu** Flutter.

                | Thành phần | Vai trò |
                | --- | --- |
                | Widget | Immutable configuration |
                | Element | Quản lý vị trí và lifecycle trong widget tree |
                | RenderObject | Layout, painting và hit testing |

                ```text
                Widget Tree → Element Tree → RenderObject Tree
                  → Layout → Paint → Compositing → Rasterization
                ```

                - [ ] Widget reconciliation
                - [ ] Element lifecycle
                - [ ] StatelessWidget vs StatefulWidget
                - [ ] BuildContext
                - [ ] InheritedWidget
                - [ ] RenderObjectWidget
                - [ ] CustomPainter
                """#),
                Item(title: "Layout Engine · Constraints", text: #"""
                # Layout Engine

                > [!NOTE]
                > **Constraints go down. Sizes go up. Parent sets position.**

                - BoxConstraints, RenderBox
                - Flex layout, intrinsic dimensions
                - Slivers, custom layout
                - Layout overflow

                ## Bài tập

                - [ ] Tự xây một Custom RenderObject
                - [ ] Layout tương tự Flexbox
                - [ ] CustomScrollView
                - [ ] SliverPersistentHeader
                - [ ] Phân tích nguyên nhân layout overflow
                """#),
                Item(title: "Rendering & Frame Performance", text: #"""
                # Rendering & Frame Performance

                - Build, layout, paint phase
                - Compositing, raster thread
                - Frame scheduling
                - `RepaintBoundary`
                - Impeller, shader compilation

                ## Ba việc khác nhau

                | Hoạt động | Xảy ra khi |
                | --- | --- |
                | Rebuild widget | Cấu hình đổi (`setState`, dependency) |
                | Relayout render object | Constraints hoặc kích thước đổi |
                | Repaint layer | Nội dung vẽ đổi, không đổi layout |

                **Tài liệu:** Flutter Architectural Overview.
                """#),
            ],
            deliverable: Item(title: "Custom RenderObject + sliver", text: #"""
            # Kết quả Phase 2

            - [ ] Giải thích được pipeline Widget → Element → RenderObject → frame
            - [ ] Custom RenderObject chạy được
            - [ ] CustomScrollView với SliverPersistentHeader
            - [ ] Báo cáo ngắn: rebuild vs relayout vs repaint trong một màn hình thật
            """#)
        ),
        Phase(
            title: "Phase 3 · State & Architecture\nTuần 6–8",
            topics: [
                Item(title: "State Management", text: #"""
                # State Management

                > [!WARNING]
                > Đừng mang tư duy React Hooks sang Flutter một cách máy móc.

                | Công nghệ | Mục đích |
                | --- | --- |
                | setState | Local widget state |
                | ValueNotifier | Lightweight reactive state |
                | InheritedWidget | Dependency propagation |
                | Provider | Dependency injection / state |
                | Riverpod | Reactive state management |
                | BLoC / Cubit | Explicit event/state architecture |

                - **Riverpod:** reactive dependency management, providers, async state, testability.
                - **BLoC:** event-driven, event transformation, state transition.

                > [!TIP]
                > Học cả Riverpod và BLoC, nhưng **không dùng cả hai trong một app**. BLoC luyện explicit state transitions; Riverpod luyện dependency graph và reactive composition.
                """#),
                Item(title: "Clean Architecture trong Flutter", text: #"""
                # Clean Architecture trong Flutter

                ```text
                lib/
                ├── app/          app.dart · router.dart
                ├── core/         network · database · error · di
                ├── features/
                │   ├── authentication/  data · domain · presentation
                │   ├── transaction/     data · domain · presentation
                │   └── dashboard/       data · domain · presentation
                └── shared/       widgets · extensions
                ```

                - [ ] Repository pattern
                - [ ] Use case
                - [ ] Dependency injection
                - [ ] Domain entities
                - [ ] DTO mapping
                - [ ] Error abstraction
                - [ ] Feature modularization
                - [ ] Dependency rules
                """#),
            ],
            deliverable: Item(title: "Transaction system", text: #"""
            # Bài tập Phase 3 — Transaction system

            - [ ] `TransactionRepository`
            - [ ] `TransferMoneyUseCase`
            - [ ] `Money` Value Object
            - [ ] `Transfer` Entity
            - [ ] `TransferState`
            - [ ] `TransactionBloc` hoặc Riverpod Notifier

            > [!CAUTION]
            > Không để business logic nằm trực tiếp trong Widget.
            """#)
        ),
        Phase(
            title: "Phase 4 · Native & Performance\nTuần 9–11",
            topics: [
                Item(title: "Platform Integration · Swift/Kotlin", text: #"""
                # Platform Integration

                Lợi thế lớn nhất từ nền tảng iOS: học cách Flutter giao tiếp với native.

                - MethodChannel, EventChannel, BasicMessageChannel
                - PlatformView
                - Plugin architecture
                - Swift / Kotlin interoperability
                - Dart FFI

                ```swift
                public class DeviceInfoPlugin: NSObject {
                    public func getDeviceName() -> String {
                        UIDevice.current.name
                    }
                }
                ```

                Sau đó expose API qua Platform Channel.

                - [ ] Custom Flutter plugin
                - [ ] Keychain bằng Swift
                - [ ] Native push notification
                - [ ] Background processing
                - [ ] Native view nhúng trong Flutter
                """#),
                Item(title: "Performance Engineering", text: #"""
                # Performance Engineering

                Flutter DevTools · CPU profiling · Memory profiling · Widget rebuild analysis · Raster performance · Image caching · Lazy loading · Isolate performance · Instruments

                ## Thực hành

                - [ ] Danh sách 10.000 transaction records
                - [ ] Đo frame rendering
                - [ ] Tối ưu scrolling
                - [ ] Phân tích memory leaks
                - [ ] So sánh CPU main isolate vs background isolate

                **Tài liệu:** Flutter Performance.
                """#),
            ],
            deliverable: Item(title: "Swift plugin + 10.000 records", text: #"""
            # Kết quả Phase 4

            - [ ] Plugin Swift dùng được qua MethodChannel/EventChannel
            - [ ] Danh sách 10.000 dòng cuộn mượt, có số đo trước/sau
            - [ ] Báo cáo profiling DevTools + Instruments
            """#)
        ),
        Phase(
            title: "Phase 5 · Production Engineering\nTuần 12–14",
            topics: [
                Item(title: "Production stack", text: #"""
                # Production Engineering

                | Nhóm | Nội dung |
                | --- | --- |
                | Networking | Dio, interceptors, retry |
                | Persistence | SQLite, Drift, secure storage |
                | Offline-first | Synchronization, conflict resolution |
                | Testing | Unit, widget, integration tests |
                | Security | Keychain, Keystore, secure storage |
                | Observability | Logging, crash reporting |
                | CI/CD | Fastlane, GitHub Actions |
                | Release | Flavors, signing, build configuration |

                **Tài liệu:** Flutter Testing, Flutter Deployment.
                """#),
            ],
            deliverable: Item(title: "App offline-first có test", text: #"""
            # Bài tập thực tế Phase 5

            - [ ] Đăng nhập và refresh token
            - [ ] Hoạt động offline
            - [ ] Lưu dữ liệu local
            - [ ] Đồng bộ khi online
            - [ ] Phục hồi sau crash
            - [ ] Xử lý API timeout
            - [ ] Không gửi duplicate requests
            - [ ] Unit và integration tests
            """#)
        ),
        Phase(
            title: "Phase 6 · Capstone\nTuần 15–16",
            topics: [
                Item(title: "Cross-platform Financial App", text: #"""
                # Capstone — Cross-platform Financial Application

                > [!TIP]
                > Không làm Todo App hay Weather App. Làm dự án đủ phức tạp để tận dụng kinh nghiệm mobile.

                ## Business requirements

                - [ ] Authentication
                - [ ] Multiple accounts
                - [ ] Transaction history
                - [ ] Money transfer
                - [ ] Offline-first
                - [ ] Background synchronization
                - [ ] Financial analytics
                - [ ] Push notifications
                - [ ] Intelligent spending insights

                ## Kiến trúc đề xuất

                ```text
                FinancialApp
                ├── App        Routing · DependencyInjection
                ├── Core       Network · Database · Security · Logging · Synchronization
                ├── Domain     Account · Transaction · Transfer
                ├── Features   Authentication · Dashboard · Transfer · Analytics
                ├── Platform   iOS · Android
                └── Shared     UI · Utilities
                ```
                """#),
            ],
            deliverable: Item(title: "Tiêu chí đánh giá capstone", text: #"""
            # Tiêu chí đánh giá

            | Tiêu chí | Kết quả mong đợi |
            | --- | --- |
            | Architecture | Phân chia domain rõ ràng |
            | State Management | Predictable state transitions |
            | Performance | Smooth scrolling và rendering |
            | Offline | Đồng bộ an toàn |
            | Native Integration | Tích hợp Swift plugin |
            | Testing | Unit, widget, integration |
            | Reliability | Xử lý failure và recovery |
            | Maintainability | Có thể mở rộng feature |
            """#)
        ),
    ]

    static let resources = #"""
    # Tài liệu nên ưu tiên

    - [ ] **Dart Language Tour** — học Dart trước khi đi sâu Flutter
    - [ ] **Flutter Documentation** — framework, widgets, rendering, app architecture
    - [ ] **Flutter in Action** — cách xây dựng ứng dụng Flutter
    - [ ] **Clean Architecture** — thiết kế app dễ maintain
    - [ ] **Designing Data-Intensive Applications** — synchronization, consistency, distributed systems

    [dart.dev/language](https://dart.dev/language) · [docs.flutter.dev](https://docs.flutter.dev)
    """#

    static let weekly = #"""
    # Kế hoạch học hàng tuần

    | Hoạt động | Giờ/tuần |
    | --- | :-: |
    | Reading & documentation | 2h |
    | Dart / Flutter exercises | 2h |
    | Capstone development | 3h |
    | Architecture review & testing | 2h |
    | **Tổng** | **9h** |
    """#

    static let competency = #"""
    # Flutter competency checklist

    Đánh dấu những năng lực đã **thực sự làm chủ**.

    ## Dart
    - [ ] Hiểu sound null safety và type system
    - [ ] Làm chủ Future và Stream
    - [ ] Hiểu Isolate và message passing
    - [ ] Xây dựng package Dart độc lập

    ## Flutter internals
    - [ ] Phân biệt Widget, Element, RenderObject
    - [ ] Hiểu BuildContext và lifecycle
    - [ ] Hiểu BoxConstraints và layout
    - [ ] Phân tích rendering và frame performance

    ## Architecture
    - [ ] Thiết kế Clean Architecture
    - [ ] Làm chủ một state management solution
    - [ ] Thiết kế dependency graph
    - [ ] Modularize ứng dụng Flutter

    ## Native & Production
    - [ ] Viết Platform Channel plugin bằng Swift
    - [ ] Tích hợp Keychain hoặc native API
    - [ ] Profiling bằng DevTools và Instruments
    - [ ] Xây dựng offline-first application
    - [ ] Viết unit, widget và integration tests
    """#

    static let vision = #"""
    # Định hướng cuối cùng

    1. **Đừng trở thành Flutter Developer chỉ biết Widget.** Hiểu rendering pipeline, Dart concurrency, memory management và platform integration.
    2. **Đừng học Flutter bằng cách chuyển cú pháp React Native sang Dart.** Đừng tìm `useMemo` hay `useCallback` tương đương một-một; hiểu widget identity, state lifecycle, rebuild và caching.
    3. **Tận dụng lợi thế iOS** để trở thành Cross-platform Engineer có chiều sâu native: Flutter + Dart + Swift + iOS lifecycle + native integration.
    """#

    static let outcome = #"""
    # Kết quả kỳ vọng sau 16 tuần

    Tự **thiết kế, xây dựng, debug và tối ưu** một ứng dụng Flutter production-oriented, và hiểu đủ sâu để quyết định:

    - Khi nào nên dùng Flutter
    - Khi nào cần native iOS
    - Hai nền tảng phối hợp với nhau thế nào

    > [!NOTE]
    > Đó mới là mục tiêu đáng hướng tới, thay vì chỉ hoàn thành một khoá học Flutter.
    """#
}
