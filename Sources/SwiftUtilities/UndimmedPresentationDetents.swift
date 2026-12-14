#if os(iOS)
import SwiftUI
import UIKit
import Combine

public extension View {
    @available(iOS 16, *)
    @ViewBuilder
    func largestUndimmedDetent(identifier: UISheetPresentationController.Detent.Identifier, selection: PresentationDetent) -> some View {
//        let detentIdentifier = UISheetPresentationController.Detent.Identifier(identifier)
        background(UndimmedSheetPresentation.Representable(largestUndimmedDetent: identifier, selection: selection))
    }
}

@available(iOS 16, *)
enum UndimmedSheetPresentation {
    struct Representable: UIViewControllerRepresentable {
        let largestUndimmedDetent: UISheetPresentationController.Detent.Identifier
        let selection: PresentationDetent

        func makeUIViewController(context: Context) -> Controller {
            return Controller(largestUndimmedDetent: largestUndimmedDetent)
        }

        func updateUIViewController(_ controller: Controller, context: Context) {
            controller.update(largestUndimmedDetent: largestUndimmedDetent)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(round(0.02 * 1_000_000_000)))
                controller.update(largestUndimmedDetent: largestUndimmedDetent)
            }
        }
    }

    final class Controller: UIViewController {
        private var observation: NSKeyValueObservation?

        private var largestUndimmedDetent: UISheetPresentationController.Detent.Identifier

        init(largestUndimmedDetent: UISheetPresentationController.Detent.Identifier) {
            self.largestUndimmedDetent = largestUndimmedDetent
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func viewDidLoad() {
            super.viewDidLoad()
            guard parent != nil || viewIfLoaded?.window != nil else { return }
            update(largestUndimmedDetent: largestUndimmedDetent)
        }
        
        override func willMove(toParent parent: UIViewController?) {
            super.willMove(toParent: parent)
            guard parent != nil else { return }
            update(largestUndimmedDetent: largestUndimmedDetent)
        }
        
        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            guard parent != nil else { return }
            update(largestUndimmedDetent: largestUndimmedDetent)
        }
        
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            update(largestUndimmedDetent: largestUndimmedDetent)
        }
        
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            update(largestUndimmedDetent: largestUndimmedDetent)
        }
        
        override func viewSafeAreaInsetsDidChange() {
            super.viewSafeAreaInsetsDidChange()
            update(largestUndimmedDetent: largestUndimmedDetent)
        }
        
        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            update(largestUndimmedDetent: largestUndimmedDetent)
        }
        
        static func sheetPresentationControllers(startingAt viewController: UIViewController?) -> [UISheetPresentationController] {
            var controllers: [UISheetPresentationController] = []
            var seen = Set<ObjectIdentifier>()
            var current = viewController
            while let vc = current {
                if let controller = vc.sheetPresentationController,
                   seen.insert(ObjectIdentifier(controller)).inserted {
                    controllers.append(controller)
                }
                if let controller = vc.popoverPresentationController?.adaptiveSheetPresentationController,
                   seen.insert(ObjectIdentifier(controller)).inserted {
                    controllers.append(controller)
                }
                current = vc.parent
            }
            return controllers
        }

        static func contains(_ viewController: UIViewController, in ancestor: UIViewController) -> Bool {
            var current: UIViewController? = viewController
            while let vc = current {
                if vc === ancestor {
                    return true
                }
                current = vc.parent
            }
            if let view = viewController.viewIfLoaded,
               let ancestorView = ancestor.viewIfLoaded,
               view.isDescendant(of: ancestorView) {
                return true
            }
            return false
        }

        static func fallbackSheetPresentationControllers(for viewController: UIViewController) -> [UISheetPresentationController] {
            guard let window = viewController.viewIfLoaded?.window else { return [] }
            var controllers: [UISheetPresentationController] = []
            var seen = Set<ObjectIdentifier>()
            var presented = window.rootViewController?.presentedViewController
            while let viewControllerCandidate = presented {
                let candidates: [UISheetPresentationController?] = [
                    viewControllerCandidate.sheetPresentationController,
                    viewControllerCandidate.popoverPresentationController?.adaptiveSheetPresentationController
                ]
                for case let controller? in candidates {
                    guard contains(viewController, in: controller.presentedViewController),
                          seen.insert(ObjectIdentifier(controller)).inserted else {
                        continue
                    }
                    controllers.append(controller)
                }
                presented = viewControllerCandidate.presentedViewController
            }
            return controllers
        }

        func update(largestUndimmedDetent: UISheetPresentationController.Detent.Identifier) {
            self.largestUndimmedDetent = largestUndimmedDetent
            guard parent != nil || viewIfLoaded?.window != nil else { return }
            
            Task { @MainActor [weak self] in
                guard let self, self.parent != nil || self.viewIfLoaded?.window != nil else { return }
                let targetDetent = self.largestUndimmedDetent
                let ancestorSheets = Self.sheetPresentationControllers(startingAt: self)
                if !ancestorSheets.isEmpty {
                    for controller in ancestorSheets {
                        apply(largestUndimmedDetent: targetDetent, to: controller)
                    }
                    return
                }

                for controller in Self.fallbackSheetPresentationControllers(for: self) {
                    apply(largestUndimmedDetent: targetDetent, to: controller)
                }
            }
        }
        
        func apply(largestUndimmedDetent: UISheetPresentationController.Detent.Identifier, to controller: UISheetPresentationController) {
            controller.prefersScrollingExpandsWhenScrolledToEdge = true
            controller.prefersEdgeAttachedInCompactHeight = true
//            controller.largestUndimmedDetentIdentifier = .large
            controller.largestUndimmedDetentIdentifier = largestUndimmedDetent
        }

        // Not called when changed programmatically
        func sheetPresentationControllerDidChangeSelectedDetentIdentifier(_ sheetPresentationController: UISheetPresentationController) {
            update(largestUndimmedDetent: largestUndimmedDetent)
        }
    }
}
#endif
