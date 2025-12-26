import Foundation
import UIKit
import Display
import TelegramPresentationData
import ComponentFlow
import ComponentDisplayAdapters
import GlassBackgroundComponent
import MultilineTextComponent
import LottieComponent
import UIKitRuntimeUtils
import BundleIconComponent
import TextBadgeComponent

import MetalKit

public final class TabBarComponent: Component {
    public final class Item: Equatable {
        public let item: UITabBarItem
        public let action: (Bool) -> Void
        public let contextAction: ((ContextGesture, ContextExtractedContentContainingView) -> Void)?
        
        fileprivate var id: AnyHashable {
            return AnyHashable(ObjectIdentifier(self.item))
        }
        
        public init(item: UITabBarItem, action: @escaping (Bool) -> Void, contextAction: ((ContextGesture, ContextExtractedContentContainingView) -> Void)?) {
            self.item = item
            self.action = action
            self.contextAction = contextAction
        }
        
        public static func ==(lhs: Item, rhs: Item) -> Bool {
            if lhs === rhs {
                return true
            }
            if lhs.item !== rhs.item {
                return false
            }
            if (lhs.contextAction == nil) != (rhs.contextAction == nil) {
                return false
            }
            return true
        }
    }
    
    public let theme: PresentationTheme
    public let items: [Item]
    public let selectedId: AnyHashable?
    public let isTablet: Bool
    
    public init(
        theme: PresentationTheme,
        items: [Item],
        selectedId: AnyHashable?,
        isTablet: Bool
    ) {
        self.theme = theme
        self.items = items
        self.selectedId = selectedId
        self.isTablet = isTablet
    }
    
    public static func ==(lhs: TabBarComponent, rhs: TabBarComponent) -> Bool {
        if lhs.theme !== rhs.theme {
            return false
        }
        if lhs.items != rhs.items {
            return false
        }
        if lhs.selectedId != rhs.selectedId {
            return false
        }
        if lhs.isTablet != rhs.isTablet {
            return false
        }
        return true
    }
    
    public final class View: UIView, UITabBarDelegate, UIGestureRecognizerDelegate {
        private let backgroundView: GlassBackgroundView
        let selectionView: GlassBackgroundView.ContentImageView
        
        public let lensRenderer = TabBarLensRenderer()
        private var lensSceneRectInSelf: CGRect = .zero
        private var lensIsActive = false
        
        let overlayCaptureContainer = UIView()
        private let nonSelectedCaptureContainer = UIView()

        private let contextGestureContainerView: ContextControllerSourceView
        private let nativeTabBar: UITabBar?
        
        var itemViews: [AnyHashable: ComponentView<Empty>] = [:]
        var selectedItemViews: [AnyHashable: ComponentView<Empty>] = [:]
        var nonSelectedItemViews: [AnyHashable: ComponentView<Empty>] = [:]

        private var itemWithActiveContextGesture: AnyHashable?
        
        private var component: TabBarComponent?
        private weak var state: EmptyComponentState?
        
        private var panGestureRecognizer: UIPanGestureRecognizer?
        private var isDraggingSelection: Bool = false
        private var selectionDragBounds: (minX: CGFloat, maxX: CGFloat)?
        private var selectionDragAnchorX: CGFloat = 0.0
//        private var selectionStartCenter: CGPoint = .zero
        
        private var selectionOriginalTransform: CATransform3D = CATransform3DIdentity
        private var selectionExpandedTransform: CATransform3D = CATransform3DIdentity
        
        private let verticalOffset: CGFloat = -1.0
        
        private let lensZoomScale: CGFloat = 1.00

        public weak var sceneSourceView: UIView?
        
        var tabBarControllerView: UIView {
            tabBarView.superview!
        }
        
        var tabBarView: UIView {
            contextGestureContainerView.superview!
        }

        public override init(frame: CGRect) {
            self.backgroundView = GlassBackgroundView()
            self.selectionView = GlassBackgroundView.ContentImageView()
            selectionView.alpha = 0
            
            self.contextGestureContainerView = ContextControllerSourceView()
            self.contextGestureContainerView.isGestureEnabled = true
            
            if #available(iOS 26.0, *) {
                self.nativeTabBar = nil
                
//                // native tab bar
//                let nativeTabBar = UITabBar()
//                self.nativeTabBar = nativeTabBar
//                
//                let itemFont = Font.semibold(10.0)
//                let itemColor: UIColor = .clear
//                
//                nativeTabBar.traitOverrides.verticalSizeClass = .unspecified
//                nativeTabBar.traitOverrides.horizontalSizeClass = .unspecified
//                nativeTabBar.standardAppearance.stackedLayoutAppearance.normal.titleTextAttributes = [
//                    .foregroundColor: itemColor,
//                    .font: itemFont
//                ]
//                nativeTabBar.standardAppearance.stackedLayoutAppearance.selected.titleTextAttributes = [
//                    .foregroundColor: itemColor,
//                    .font: itemFont
//                ]
//                nativeTabBar.standardAppearance.inlineLayoutAppearance.normal.titleTextAttributes = [
//                    .foregroundColor: itemColor,
//                    .font: itemFont
//                ]
//                nativeTabBar.standardAppearance.inlineLayoutAppearance.selected.titleTextAttributes = [
//                    .foregroundColor: itemColor,
//                    .font: itemFont
//                ]
//                nativeTabBar.standardAppearance.compactInlineLayoutAppearance.normal.titleTextAttributes = [
//                    .foregroundColor: itemColor,
//                    .font: itemFont
//                ]
//                nativeTabBar.standardAppearance.compactInlineLayoutAppearance.selected.titleTextAttributes = [
//                    .foregroundColor: itemColor,
//                    .font: itemFont
//                ]
            } else {
                self.nativeTabBar = nil
            }
            
            super.init(frame: frame)
            
            if #available(iOS 17.0, *) {
                self.traitOverrides.verticalSizeClass = .compact
                self.traitOverrides.horizontalSizeClass = .compact
            }
            
            self.overlayCaptureContainer.isUserInteractionEnabled = false
            self.overlayCaptureContainer.backgroundColor = .clear
            
            nonSelectedCaptureContainer.isUserInteractionEnabled = false
            nonSelectedCaptureContainer.backgroundColor = .clear
            
            self.lensRenderer.tabBarComponentView = self

            self.addSubview(self.contextGestureContainerView)
            
            if let nativeTabBar = self.nativeTabBar {
                self.contextGestureContainerView.addSubview(nativeTabBar)
                nativeTabBar.delegate = self
                /*let longPressGesture = UILongPressGestureRecognizer(target: self, action: #selector(self.onLongPressGesture(_:)))
                longPressGesture.delegate = self
                self.addGestureRecognizer(longPressGesture)*/
            } else {
                self.contextGestureContainerView.addSubview(self.backgroundView)
                self.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(self.onTapGesture(_:))))

                // 🔽 новый pan-gesture для drag’а по таббару
                let pan = UIPanGestureRecognizer(target: self, action: #selector(self.onPanGesture(_:)))
                pan.delegate = self
                self.addGestureRecognizer(pan)
                self.panGestureRecognizer = pan
            }
            
            self.contextGestureContainerView.shouldBegin = { [weak self] point in
                guard let self, let component = self.component else {
                    return false
                }
                for (id, itemView) in self.itemViews {
                    if let itemView = itemView.view {
                        if self.convert(itemView.bounds, from: itemView).contains(point) {
                            guard let item = component.items.first(where: { $0.id == id }) else {
                                return false
                            }
                            if item.contextAction == nil {
                                return false
                            }
                            
                            self.itemWithActiveContextGesture = id
                            
                            let startPoint = point
                            self.contextGestureContainerView.contextGesture?.externalUpdated = { [weak self] _, point in
                                guard let self else {
                                    return
                                }
                                
                                let dist = sqrt(pow(startPoint.x - point.x, 2.0) + pow(startPoint.y - point.y, 2.0))
                                if dist > 10.0 {
                                    self.contextGestureContainerView.contextGesture?.cancel()
                                }
                            }
                            
                            return true
                        }
                    }
                }
                return false
            }
            self.contextGestureContainerView.customActivationProgress = { [weak self] _, _ in
                let _ = self
                return
                /*guard let self, let itemWithActiveContextGesture = self.itemWithActiveContextGesture else {
                    return
                }
                guard let itemView = self.itemViews[itemWithActiveContextGesture]?.view else {
                    return
                }
                let scaleSide = itemView.bounds.width
                let minScale: CGFloat = max(0.7, (scaleSide - 15.0) / scaleSide)
                let currentScale = 1.0 * (1.0 - progress) + minScale * progress

                switch update {
                case .update:
                    let sublayerTransform = CATransform3DScale(CATransform3DIdentity, currentScale, currentScale, 1.0)
                    itemView.layer.sublayerTransform = sublayerTransform
                case .begin:
                    let sublayerTransform = CATransform3DScale(CATransform3DIdentity, currentScale, currentScale, 1.0)
                    itemView.layer.sublayerTransform = sublayerTransform
                case .ended:
                    let sublayerTransform = CATransform3DScale(CATransform3DIdentity, currentScale, currentScale, 1.0)
                    let previousTransform = itemView.layer.sublayerTransform
                    itemView.layer.sublayerTransform = sublayerTransform

                    itemView.layer.animate(from: NSValue(caTransform3D: previousTransform), to: NSValue(caTransform3D: sublayerTransform), keyPath: "sublayerTransform", timingFunction: CAMediaTimingFunctionName.easeOut.rawValue, duration: 0.2)
                }*/
            }
            self.contextGestureContainerView.activated = { [weak self] gesture, _ in
                guard let self, let component = self.component else {
                    return
                }
                guard let itemWithActiveContextGesture = self.itemWithActiveContextGesture else {
                    return
                }
                
                var itemView: ItemComponent.View?
                if self.nativeTabBar != nil {
                    itemView = self.selectedItemViews[itemWithActiveContextGesture]?.view as? ItemComponent.View
                } else {
                    itemView = self.itemViews[itemWithActiveContextGesture]?.view as? ItemComponent.View
                }
                
                guard let itemView else {
                    return
                }
                
                DispatchQueue.main.async { [weak self] in
                    guard let self else {
                        return
                    }
                    if let nativeTabBar = self.nativeTabBar {
                        func cancelGestures(view: UIView) {
                            for recognizer in view.gestureRecognizers ?? [] {
                                if NSStringFromClass(type(of: recognizer)).contains("sSelectionGestureRecognizer") {
                                    recognizer.state = .cancelled
                                }
                            }
                            for subview in view.subviews {
                                cancelGestures(view: subview)
                            }
                        }
                        
                        cancelGestures(view: nativeTabBar)
                    }
                }
                
                guard let item = component.items.first(where: { $0.id == itemWithActiveContextGesture }) else {
                    return
                }
                item.contextAction?(gesture, itemView.contextContainerView)
            }
        }
        
        required public init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }
        
        deinit {
            stopDisplayLink()
        }

        
        public func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
            guard let component = self.component else {
                return
            }
            if let index = tabBar.items?.firstIndex(where: { $0 === item }) {
                if index < component.items.count {
                    component.items[index].action(false)
                }
            }
        }
        
        public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            return true
        }

        
        public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            super.touchesBegan(touches, with: event)
            guard let touch = touches.first else { return }
            
            isTouchFinishHandled = false
            
            touchBegan(locationInBackground: touch.location(in: backgroundView))
        }
        
        public override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            super.touchesMoved(touches, with: event)
            guard let touch = touches.first else { return }
            touchMoved(locationInBackground: touch.location(in: backgroundView))
        }
        
        public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            super.touchesEnded(touches, with: event)
            if !isTouchFinishHandled { // && !isPanActive {
                isTouchFinishHandled = true
                guard let touch = touches.first else { return }
                touchFinished(locationInBackground: touch.location(in: backgroundView))
            }
        }
        
        public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            super.touchesCancelled(touches, with: event)
            
            if !isTouchFinishHandled && !isPanActive {
                isTouchFinishHandled = true
                guard let touch = touches.first else { return }
                touchFinished(locationInBackground: touch.location(in: backgroundView))
            }
        }
        
        private var selectionStartCenterX: CGFloat = 0.0

        private let tabBarZoomAnimationDuration: CGFloat = 0.25
        private let tabBarZoomScale: CGFloat = 1.04
        private let selectedTabItemZoomScale: CGFloat = 1.2
        
        let selectionViewCopy = UIView()
        
        public var isTouchFinishHandled = false
        public var isPanActive = false
        
        private var displayLink: CADisplayLink?
        private var lastTimestamp: CFTimeInterval?
        
        private var targetLensRatioX: CGFloat = 0
        private var currentLensRatioX: CGFloat = 0
        
        private var currentVelocity: CGFloat = 0

        private var targetLensExpand: CGFloat = 0
        private var currentLensExpand: Double = 1.0
        private var currentLensExpandVelocity: Double = 0.0

        private var currentLensZoomRatio: Double = 0.0
        private var targetLensZoomRatio: Double = 0.0

        private var currentTabZoomRatio: Double = 0.0
        private var targetTabZoomRatio: Double = 0.0

        private var xZoomMultiplier: Double = 0.25
        private var yZoomMultiplier: Double = 0.34
        private var tabBarZoomMultiplier: Double = 0.04
        private var currentTabBarZoom: Double = 1
        private var selectedIconZoomMultiplier: Double = 0.2
        private var currentSelectedIconZoom: Double = 1

        private var initialDiffXToClosestTab: CGFloat = 0

        private var minX: CGFloat = 0
        private var maxX: CGFloat = 0
        private var widthX: CGFloat = 0
        private var toMtkCoefficient: CGFloat = 0
        

        
        func initSelectionPill() {
            findLensXBounds()

            selectionViewCopy.backgroundColor = UIColor(argb: 0x11111111)
            selectionViewCopy.frame = selectionView.frame
            selectionViewCopy.layer.cornerRadius = selectionViewCopy.bounds.height / 2
            selectionView.superview!.addSubview(selectionViewCopy)
            
            currentLensRatioX = xToRatio(x: selectionViewCopy.center.x)
            targetLensRatioX = currentLensRatioX
        }

        func startDisplayLink() {
            guard displayLink == nil else { return }

            let link = CADisplayLink(target: self, selector: #selector(handleDisplayLink(_:)))
            // .common — чтобы не стопорилось при скролле и т.п.
            link.add(to: .main, forMode: .common)
            displayLink = link
        }
        
        func stopDisplayLink() {
            displayLink?.invalidate()
            displayLink = nil
            lastTimestamp = nil
        }

        @objc private func handleDisplayLink(_ link: CADisplayLink) {
            let timestamp = link.timestamp
            
            let dt: CFTimeInterval
            if let last = lastTimestamp {
                dt = timestamp - last
            } else {
                dt = 1.0 / Double(link.preferredFramesPerSecond == 0 ? 60 : link.preferredFramesPerSecond)
            }
            lastTimestamp = timestamp
            
//            if dt > 0.017 {
//                print("!!!dt: \(dt)")
//            }
            
            updateLensPhysics(dt: dt)
            
            let zoomedToMtkCoefficient = toMtkCoefficient * currentTabBarZoom
//            let toMtkOffset = 0.5 * (1.0 - zoomedToMtkCoefficient)

//            currentLensRatioX * toMtkCoefficient * currentTabBarZoom + 1.0/2 - toMtkCoefficient * currentTabBarZoom/2
//            toMtkCoefficient * currentTabBarZoom * (currentLensRatioX - 1/2) + 1/2
            
//            lensRenderer.currentLensRatioX = currentLensRatioX * zoomedToMtkCoefficient + toMtkOffset
            lensRenderer.currentLensRatioX = zoomedToMtkCoefficient * (currentLensRatioX - 0.5) + 0.5
            lensRenderer.lensSize = selectionViewCopy.layer.frame.size
            
            lensRenderer.lensZoomProgress = Float(currentLensZoomRatio)

            
            if currentLensZoomRatio > 0.01 {
                if !lensIsActive {
                    lensIsActive = true
                    
                    lensRenderer.mtkView.alpha = 1
                    selectionViewCopy.alpha = 0
                }

                if lensIsActive {
                    lensRenderer.mtkView.draw()
                }
            } else {
                if lensIsActive {
                    lensIsActive = false

                    lensRenderer.mtkView.alpha = 0
                    selectionViewCopy.alpha = 1
                }
            }
        }
        
        var scheduledTabSwitch: (() -> Void)?
        
        func updateLensPhysics(dt: Double) {
            // movement
            
            let springSpeed: Double = 20
            let maxSpeed: Double = 3.5

            let dx = targetLensRatioX - currentLensRatioX

            let desiredStep = dx * springSpeed * dt

            let maxStep = maxSpeed * dt

            let step: Double
            if abs(desiredStep) > maxStep {
                step = (desiredStep > 0 ? 1 : -1) * maxStep
            } else {
                step = desiredStep
            }

            currentLensRatioX += step
            
            
            // inertia
            
            let v = dx / dt
            let dv = v - currentVelocity
            currentVelocity = v

            let a = dv / dt
            if abs(a) > 500 {
                return
            }
            
            targetLensExpand = exp(0.002 * a)

            
            let omega: Double = 10.0
            let zeta:  Double = 0.35

            let k = omega * omega
            let c = 2.0 * zeta * omega

            let displacement = currentLensExpand - targetLensExpand

            let accelExpand = -k * displacement - c * currentLensExpandVelocity

            currentLensExpandVelocity += accelExpand * dt
            currentLensExpand += currentLensExpandVelocity * dt

//            currentLensExpand = max(0.75, min(1.3333, currentLensExpand))
//            currentLensExpand = max(0.9, min(1.0/0.9, currentLensExpand))
            currentLensExpand = max(0.8, min(1.25, currentLensExpand))

            
            if let scheduledTabSwitch, abs(targetLensRatioX - currentLensRatioX) < 0.01 {
                scheduledTabSwitch()
                self.scheduledTabSwitch = nil
            }
            
            updateLensZoom(dt: dt)
            
            
            let expand = currentLensExpand
            let expandX = 1.0 / expand
            let expandY = expand

            let xZoom = xZoomMultiplier * currentLensZoomRatio + 1.0
            let yZoom = yZoomMultiplier * currentLensZoomRatio + 1.0

            
            setSelectionViewCopy(ratioX: currentLensRatioX)
            selectionViewCopy.layer.transform = CATransform3DMakeScale(expandX * xZoom, expandY * yZoom, 1.0)
            
            
            
            if targetTabZoomRatio > 0 && targetLensZoomRatio < 1 && abs(targetLensZoomRatio - currentLensZoomRatio) < 0.1 {
                targetTabZoomRatio = 0
            }

            updateTabZoom(dt: dt)
            currentTabBarZoom = tabBarZoomMultiplier * currentTabZoomRatio + 1.0
            tabBarView.layer.sublayerTransform = CATransform3DMakeScale(currentTabBarZoom, currentTabBarZoom, 1.0)

            currentSelectedIconZoom = selectedIconZoomMultiplier * currentTabZoomRatio + 1.0
            lensRenderer.updateOverlay(zoom: currentSelectedIconZoom)
        }
        

        func updateTabZoom(dt: Double) {
            let openingSpeed: Double = 18.0
            let closingSpeed: Double = 10.0

            let speed: Double = (targetTabZoomRatio < currentTabZoomRatio) ? closingSpeed : openingSpeed
            let t = min(1.0, speed * dt)
            currentTabZoomRatio += (targetTabZoomRatio - currentTabZoomRatio) * t
        }

        func updateLensZoom(dt: Double) {
            let openingSpeed: Double = 18.0
            let closingSpeed: Double = 18.0

            let speed: Double = (targetLensZoomRatio < currentLensZoomRatio) ? closingSpeed : openingSpeed
            let t = min(1.0, speed * dt)
            currentLensZoomRatio += (targetLensZoomRatio - currentLensZoomRatio) * t
        }


        func setInitialLensX() {
            currentLensRatioX = xToRatio(x: selectionViewCopy.center.x)
        }
        
        func findLensXBounds() {
            var minX = CGFloat.greatestFiniteMagnitude
            var maxX = -CGFloat.greatestFiniteMagnitude

            for (_, itemView) in itemViews {
                guard let v = itemView.view else { continue }
                minX = min(minX, v.center.x)
                maxX = max(maxX, v.center.x)
            }
            self.minX = minX
            self.maxX = maxX
            self.widthX = maxX - minX
            
            toMtkCoefficient = widthX / tabBarControllerView.bounds.width
//            toMtkOffset = (1.0 - toMtkCoefficient * 1.04)/2
        }
        
        func xToRatio(x: CGFloat) -> CGFloat {
            min(max((x - minX) / widthX, 0), 1)
        }

        func xFromRatio(ratioX: CGFloat) -> CGFloat {
            minX + widthX * ratioX
        }

        func updateTargetLens(x: CGFloat) {
            targetLensRatioX = xToRatio(x: x)
        }
        
        func setSelectionViewCopy(ratioX: CGFloat) {
            let targetLensX = xFromRatio(ratioX: ratioX)
            
            selectionViewCopy.center = CGPoint(x: targetLensX, y: selectionViewCopy.center.y)
        }
        
        func setSelectionViewCopy(transform: CATransform3D) {
            selectionViewCopy.layer.transform = transform
        }

        
        

        func touchBegan(locationInBackground: CGPoint) {
            DispatchQueue.main.async {
                self.lensRenderer.updateScene()
            }
            
            scheduledTabSwitch = nil
            setInitialLensX()
            
            targetLensZoomRatio = 1
            targetTabZoomRatio = 1
            
            
            let itemRow = closestItem(in: backgroundView, toX: locationInBackground.x)!
            
            unhighlightSelectedItem()

            
            initialDiffXToClosestTab = itemRow.distX
            updateTargetLens(x: itemRow.centerXInDrag)
            
        }
        
        func touchMoved(locationInBackground: CGPoint) {
            updateTargetLens(x: locationInBackground.x + initialDiffXToClosestTab)
        }
        
        func touchFinished(locationInBackground: CGPoint) {
            let itemRow = closestItem(in: backgroundView, toX: locationInBackground.x + initialDiffXToClosestTab)!
            
            targetLensZoomRatio = 0
            
            updateTargetLens(x: itemRow.centerXInDrag)
            
            let item = component!.items.first(where: { $0.id == itemRow.id })!
            
            scheduledTabSwitch = { [weak self] in
                _ = self
                item.action(false)
                self?.highlightBackSelectedItem()
            }
        }
            

        
        private func closestItem(in dragContainer: UIView, toX xInDrag: CGFloat)
        -> (i: Int, id: AnyHashable, centerXInDrag: CGFloat, centerXInSelf: CGFloat, distX: CGFloat, itemView: ComponentView<Empty>)? {
            var best: (i: Int, id: AnyHashable, centerXInDrag: CGFloat, centerXInSelf: CGFloat, dist: CGFloat, itemView: ComponentView<Empty>)?

            for (i, (id, itemView)) in self.itemViews.enumerated() {
                guard let v = itemView.view, let sv = v.superview else { continue }

                let centerInDrag = dragContainer.convert(v.center, from: sv).x
                let centerInSelf = self.convert(v.center, from: sv).x

                let dist = centerInDrag - xInDrag
                let d = abs(dist)
                if let b = best {
                    if d < abs(b.dist) {
                        best = (i, id, centerInDrag, centerInSelf, dist, itemView)
                    }
                } else {
                    best = (i, id, centerInDrag, centerInSelf, dist, itemView)
                }
            }

            guard let best else { return nil }
            return (best.i, best.id, best.centerXInDrag, best.centerXInSelf, best.dist, best.itemView)
        }

        
        private var pendingTapId: AnyHashable?
        private var explicitlySelectedByTapId: AnyHashable?
        private var suppressFinishActionOnce: Bool = false
        private var pendingDragSelectId: AnyHashable?

        private var deselectOverlay: ComponentView<Empty>?
        private var deselectOverlayHostId: AnyHashable?
        private var deselectOverlayIsActive: Bool = false

        var unhighlightSelectedItemId: AnyHashable?

        private func unhighlightSelectedItem() {
            guard let component = self.component,
                  let selectedId = component.selectedId,
                  let item = component.items.first(where: { $0.id == selectedId }),
                  let hostComponentView = self.itemViews[selectedId],
                  let host = hostComponentView.view as? ItemComponent.View
            else { return }
            
            _ = hostComponentView.update(
                transition: .immediate,
                component: AnyComponent(ItemComponent(
                    item: item,
                    theme: component.theme,
                    isSelected: false
                )),
                environment: {},
                containerSize: host.bounds.size
            )
            
            unhighlightSelectedItemId = selectedId
        }
        
        private func highlightBackSelectedItem() {
            guard let component = self.component,
                  let selectedId = component.selectedId,
                  selectedId == unhighlightSelectedItemId,
                  let item = component.items.first(where: { $0.id == selectedId }),
                  let hostComponentView = self.itemViews[selectedId],
                  let host = hostComponentView.view as? ItemComponent.View
            else { return }

            _ = hostComponentView.update(
                transition: .immediate,
                component: AnyComponent(ItemComponent(
                    item: item,
                    theme: component.theme,
                    isSelected: true
                )),
                environment: {},
                containerSize: host.bounds.size
            )
            
            unhighlightSelectedItemId = nil
        }


        
        
        @objc private func onLongPressGesture(_ recognizer: UILongPressGestureRecognizer) {
            if case .began = recognizer.state {
                if let nativeTabBar = self.nativeTabBar {
                    func cancelGestures(view: UIView) {
                        for recognizer in view.gestureRecognizers ?? [] {
                            if NSStringFromClass(type(of: recognizer)).contains("sSelectionGestureRecognizer") {
                                recognizer.state = .cancelled
                            }
                        }
                        for subview in view.subviews {
                            cancelGestures(view: subview)
                        }
                    }
                    
                    cancelGestures(view: nativeTabBar)
                }
            }
        }
        
        @objc private func onTapGesture(_ recognizer: UITapGestureRecognizer) {
            if !self.isTouchFinishHandled {
                self.isTouchFinishHandled = true
                self.touchFinished(locationInBackground: recognizer.location(in: backgroundView))
            }
        }

        @objc private func onPanGesture(_ recognizer: UIPanGestureRecognizer) {
            guard self.nativeTabBar == nil else {
                return
            }
            switch recognizer.state {
            case .began:
                isPanActive = true

            case .changed:
                let locationInBackground = recognizer.location(in: backgroundView)
                touchMoved(locationInBackground: locationInBackground)

            case .ended, .cancelled, .failed:
                isPanActive = false
                if !isTouchFinishHandled {
                    isTouchFinishHandled = true
                    let locationInBackground = recognizer.location(in: backgroundView)
                    touchFinished(locationInBackground: locationInBackground)
                }

            default:
                break
            }
        }

        override public func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            return super.hitTest(point, with: event)
        }
        
        public func frameForItem(at index: Int) -> CGRect? {
            guard let component = self.component else {
                return nil
            }
            if index < 0 || index >= component.items.count {
                return nil
            }
            guard let itemView = self.itemViews[component.items[index].id]?.view else {
                return nil
            }
            return self.convert(itemView.bounds, from: itemView)
        }
        
        public override func didMoveToWindow() {
            super.didMoveToWindow()

            self.state?.updated()
            
//            if #available(iOS 26.0, *) {
//            } else {
                initLens()
                startDisplayLink()
//            }
        }
        
        public var isLensInitilized = false
        
        func initLens() {
            guard !isLensInitilized else { return }
            isLensInitilized = true

            initSelectionPill()
            
            guard let (sceneImage, overlayImage, nonSelectedImage, sceneRectInSelf, viewToSnapshot, sceneRectInWindow) = self.makeLensTextures() else {
                return
            }
            
            let centerY = (selectionViewCopy.center.y - sceneRectInSelf.origin.y) / sceneRectInSelf.height
            lensRenderer.lensCenter.y = Float(centerY)

            lensRenderer.setTextures(scene: sceneImage, overlay: overlayImage, nonSelected: nonSelectedImage, viewToSnapshot: viewToSnapshot, rectInWindow: sceneRectInWindow, rectInSelf: sceneRectInSelf)
                
            lensIsActive = true

            window!.addSubview(lensRenderer.mtkView)
            lensRenderer.mtkView.frame = sceneRectInWindow
        }

        func update(component: TabBarComponent, availableSize: CGSize, state: EmptyComponentState, environment: Environment<Empty>, transition: ComponentTransition) -> CGSize {
            let innerInset: CGFloat = 3.0
            
            let availableSize = CGSize(width: min(500.0, availableSize.width), height: availableSize.height)
            
            let previousComponent = self.component
            self.component = component
            self.state = state
            
            self.overrideUserInterfaceStyle = component.theme.overallDarkAppearance ? .dark : .light
            
            if let nativeTabBar = self.nativeTabBar {
                if previousComponent?.items.map(\.item.title) != component.items.map(\.item.title) {
                    let items: [UITabBarItem] = (0 ..< component.items.count).map { i in
                        return UITabBarItem(title: component.items[i].item.title, image: nil, tag: i)
                    }
                    nativeTabBar.items = items
                    for (_, itemView) in self.itemViews {
                        itemView.view?.removeFromSuperview()
                    }
                    for (_, selectedItemView) in self.selectedItemViews {
                        selectedItemView.view?.removeFromSuperview()
                    }
                    if let index = component.items.firstIndex(where: { $0.id == component.selectedId }) {
                        nativeTabBar.selectedItem = nativeTabBar.items?[index]
                    }
                }
                
                nativeTabBar.frame = CGRect(origin: CGPoint(), size: CGSize(width: availableSize.width, height: component.isTablet ? 74.0 : 83.0))
                nativeTabBar.layoutSubviews()
            }
            
            var nativeItemContainers: [Int: UIView] = [:]
            var nativeSelectedItemContainers: [Int: UIView] = [:]
            if let nativeTabBar = self.nativeTabBar {
                for subview in nativeTabBar.subviews {
                    if NSStringFromClass(type(of: subview)).contains("PlatterView") {
                        for subview in subview.subviews {
                            if NSStringFromClass(type(of: subview)).hasSuffix("SelectedContentView") {
                                for subview in subview.subviews {
                                    if NSStringFromClass(type(of: subview)).hasSuffix("TabButton") {
                                        nativeSelectedItemContainers[nativeSelectedItemContainers.count] = subview
                                    }
                                }
                            } else if NSStringFromClass(type(of: subview)).hasSuffix("ContentView") {
                                for subview in subview.subviews {
                                    if NSStringFromClass(type(of: subview)).hasSuffix("TabButton") {
                                        nativeItemContainers[nativeItemContainers.count] = subview
                                    }
                                }
                            }
                        }
                    }
                }
            }
            
            var itemSize = CGSize(width: floor((availableSize.width - innerInset * 2.0) / CGFloat(component.items.count)), height: 56.0)
            itemSize.width = min(94.0, itemSize.width)
            
            if let itemContainer = nativeItemContainers[0] {
                itemSize = itemContainer.bounds.size
            }
            
            let contentHeight = itemSize.height + innerInset * 2.0
            var contentWidth: CGFloat = innerInset
            
            if self.selectionView.image?.size.height != itemSize.height {
                self.selectionView.image = generateStretchableFilledCircleImage(radius: itemSize.height * 0.5, color: .white)?.withRenderingMode(.alwaysTemplate)
            }
            self.selectionView.tintColor = component.theme.list.itemPrimaryTextColor.withMultipliedAlpha(0.05)
            
            var validIds: [AnyHashable] = []
            var selectionFrame: CGRect?
            for index in 0 ..< component.items.count {
                let item = component.items[index]
                validIds.append(item.id)
                
                let itemView: ComponentView<Empty>
                var itemTransition = transition
                
                if let current = self.itemViews[item.id] {
                    itemView = current
                } else {
                    itemTransition = itemTransition.withAnimation(.none)
                    itemView = ComponentView()
                    self.itemViews[item.id] = itemView
                }
                
                let selectedItemView: ComponentView<Empty>
                if let current = self.selectedItemViews[item.id] {
                    selectedItemView = current
                } else {
                    selectedItemView = ComponentView()
                    self.selectedItemViews[item.id] = selectedItemView
                }
                
                let isItemSelected = component.selectedId == item.id
                
                let _ = itemView.update(
                    transition: itemTransition,
                    component: AnyComponent(ItemComponent(
                        item: item,
                        theme: component.theme,
                        isSelected: self.nativeTabBar == nil ? isItemSelected : false
                    )),
                    environment: {},
                    containerSize: itemSize
                )
                let _ = selectedItemView.update(
                    transition: itemTransition,
                    component: AnyComponent(ItemComponent(
                        item: item,
                        theme: component.theme,
                        isSelected: true
                    )),
                    environment: {},
                    containerSize: itemSize
                )
                
                let nonSelectedItemView: ComponentView<Empty>
                if let current = self.nonSelectedItemViews[item.id] {
                    nonSelectedItemView = current
                } else {
                    nonSelectedItemView = ComponentView()
                    self.nonSelectedItemViews[item.id] = nonSelectedItemView
                }

                let _ = nonSelectedItemView.update(
                    transition: itemTransition.withAnimation(.none),
                    component: AnyComponent(ItemComponent(
                        item: item,
                        theme: component.theme,
                        isSelected: false
                    )),
                    environment: {},
                    containerSize: itemSize
                )

                
                let itemFrame = CGRect(origin: CGPoint(x: contentWidth, y: floor((contentHeight - itemSize.height) * 0.5)), size: itemSize)
                if let itemComponentView = itemView.view as? ItemComponent.View,
                   let selectedItemComponentView = selectedItemView.view as? ItemComponent.View,
                   let nonSelectedComponentView = nonSelectedItemView.view as? ItemComponent.View {

                    if itemComponentView.superview == nil {
                        itemComponentView.isUserInteractionEnabled = false
                        selectedItemComponentView.isUserInteractionEnabled = false
                        nonSelectedComponentView.isUserInteractionEnabled = false

                        if self.nativeTabBar != nil {
                            if let itemContainer = nativeItemContainers[index] {
                                itemContainer.addSubview(itemComponentView)
                            }
                            if let itemContainer = nativeSelectedItemContainers[index] {
                                itemContainer.addSubview(selectedItemComponentView)
                            }
                        } else {
                            self.contextGestureContainerView.addSubview(itemComponentView)
                        }
                    }
                    if self.nativeTabBar != nil {
                        if let parentView = itemComponentView.superview {
                            let itemFrame = CGRect(origin: CGPoint(x: floor((parentView.bounds.width - itemSize.width) * 0.5), y: floor((parentView.bounds.height - itemSize.height) * 0.5)), size: itemSize)
                            itemTransition.setFrame(view: itemComponentView, frame: itemFrame)
                            itemTransition.setFrame(view: selectedItemComponentView, frame: itemFrame)
                        }
                    } else {
                        itemTransition.setFrame(view: itemComponentView, frame: itemFrame)
                        
                        if selectedItemComponentView.superview == nil {
                            self.overlayCaptureContainer.addSubview(selectedItemComponentView)
                        }
                        selectedItemComponentView.frame = itemFrame
                        
                        if nonSelectedComponentView.superview == nil {
                            self.nonSelectedCaptureContainer.addSubview(nonSelectedComponentView)
                        }
                        nonSelectedComponentView.frame = itemFrame
                    }
                    
                    if let previousComponent, previousComponent.selectedId != item.id, isItemSelected {
                        itemComponentView.playSelectionAnimation()
                        selectedItemComponentView.playSelectionAnimation()
                    }
                }
                if isItemSelected {
                    selectionFrame = itemFrame
                }
                
                contentWidth += itemFrame.width
            }
            contentWidth += innerInset
            
            var removeIds: [AnyHashable] = []
            for (id, itemView) in self.itemViews {
                if !validIds.contains(id) {
                    removeIds.append(id)
                    itemView.view?.removeFromSuperview()
                    self.selectedItemViews[id]?.view?.removeFromSuperview()
                    self.nonSelectedItemViews[id]?.view?.removeFromSuperview()
                }
            }
            for id in removeIds {
                self.itemViews.removeValue(forKey: id)
                self.selectedItemViews.removeValue(forKey: id)
                self.nonSelectedItemViews.removeValue(forKey: id)   // ⬅️
            }
            
            if let selectionFrame, self.nativeTabBar == nil {
                var selectionViewTransition = transition
                if self.selectionView.superview == nil {
                    selectionViewTransition = selectionViewTransition.withAnimation(.none)
                    self.backgroundView.contentView.addSubview(self.selectionView)
                }
                selectionViewTransition.setFrame(view: self.selectionView, frame: selectionFrame)
            } else if self.selectionView.superview != nil {
                self.selectionView.removeFromSuperview()
            }
            
            let size = CGSize(width: min(availableSize.width, contentWidth), height: contentHeight)

            let yOffset: CGFloat = 0

            self.backgroundView.update(
                size: size,
                cornerRadius: size.height * 0.5,
                isDark: component.theme.overallDarkAppearance,
                tintColor: .init(kind: .panel, color: component.theme.chat.inputPanel.inputBackgroundColor.withMultipliedAlpha(0.7)),
                transition: transition
            )

            // overlay-контейнер (для Metal-линзы), чтобы координаты совпадали
            self.overlayCaptureContainer.frame = CGRect(origin: CGPoint(x: 0.0, y: yOffset), size: size)
            self.nonSelectedCaptureContainer.frame = self.overlayCaptureContainer.frame   // ⬅️

            if self.nativeTabBar != nil {
                let finalSize = CGSize(width: availableSize.width, height: 62.0)
                transition.setFrame(
                    view: self.contextGestureContainerView,
                    frame: CGRect(origin: CGPoint(x: 0.0, y: yOffset), size: finalSize)
                )
                return finalSize
            } else {
                transition.setFrame(
                    view: self.contextGestureContainerView,
                    frame: CGRect(origin: CGPoint(x: 0.0, y: yOffset), size: size)
                )
                return size
            }
        }
        
        private func makeLensTextures() -> (scene: UIImage,
                                            overlay: UIImage,
                                            nonSelected: UIImage,
                                            sceneRectInSelf: CGRect,
                                            sceneViewToCapture: UIView,
                                            sceneRectInWindow: CGRect)?
        {
            guard let window = self.window else {
                return nil
            }
            
            struct ReparentedView {
                weak var view: UIView?
                weak var superview: UIView?
                let indexInSuperview: Int
                let frameInSuperview: CGRect
                let frameInWindow: CGRect
            }
            
            var reparented: [ReparentedView] = []

            func moveToWindowIfNeeded(_ view: UIView) {
                // интересуют только вьюхи, которые реально в этом window
                guard view.window === window,
                      let superview = view.superview
                else {
                    return
                }

                let frameInSuperview = view.frame
                let frameInWindow = superview.convert(frameInSuperview, to: window)
                let index = superview.subviews.firstIndex(of: view) ?? superview.subviews.count - 1

                reparented.append(
                    ReparentedView(
                        view: view,
                        superview: superview,
                        indexInSuperview: index,
                        frameInSuperview: frameInSuperview,
                        frameInWindow: frameInWindow
                    )
                )

                CATransaction.begin()
                CATransaction.setDisableActions(true)
                window.insertSubview(view, aboveSubview: viewToSnapshot)
                view.frame = frameInWindow
                CATransaction.commit()
            }


            let lensCenterInSelf = self.selectionView.center
            let lensCenterInWindow = self.convert(lensCenterInSelf, to: window)

            let lensHalfHeight = CGFloat(self.lensRenderer.baseLensHalfSizePoints.y)
            let margin: CGFloat = 7.0
            let totalHalfHeight = lensHalfHeight + margin

            let viewToSnapshot = tabBarControllerView



            moveToWindowIfNeeded(selectionView)
            
            moveToWindowIfNeeded(selectionViewCopy)

            for (_, componentView) in itemViews {
                if let v = componentView.view {
                    moveToWindowIfNeeded(v)
                }
            }

            for (_, componentView) in selectedItemViews {
                if let v = componentView.view {
                    moveToWindowIfNeeded(v)
                }
            }

            for (_, componentView) in nonSelectedItemViews {
                if let v = componentView.view {
                    moveToWindowIfNeeded(v)
                }
            }

            
            // Полоска вокруг линзы по всей ширине экрана
            var sceneRectInWindow = CGRect(
                x: viewToSnapshot.bounds.minX,
                y: lensCenterInWindow.y - totalHalfHeight,
                width: viewToSnapshot.bounds.width,
                height: totalHalfHeight * 2.0
            )
            sceneRectInWindow = sceneRectInWindow.intersection(viewToSnapshot.bounds)
            guard !sceneRectInWindow.isEmpty,
                  sceneRectInWindow.width > 0.0,
                  sceneRectInWindow.height > 0.0 else {
                return nil
            }

            let sceneRectSelf = self.convert(sceneRectInWindow, from: window)
            let sceneSize = sceneRectInWindow.size

            UIGraphicsBeginImageContextWithOptions(sceneSize, false, UIScreen.main.scale)
            if let ctx = UIGraphicsGetCurrentContext() {
                // сдвигаем так, чтобы нужная полоска оказалась в (0,0..sceneSize)
                ctx.translateBy(x: -sceneRectInWindow.origin.x, y: -sceneRectInWindow.origin.y)
                viewToSnapshot.drawHierarchy(in: viewToSnapshot.bounds, afterScreenUpdates: true)
            }
            let sceneImage = UIGraphicsGetImageFromCurrentImageContext()
            UIGraphicsEndImageContext()
            
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for info in reparented {
                guard
                    let view = info.view,
                    let superview = info.superview
                else { continue }

                superview.insertSubview(view, at: info.indexInSuperview)
                view.frame = info.frameInSuperview
            }
            CATransaction.commit()

            guard let sceneImage else {
                return nil
            }
            
            let overlaySize = sceneRectSelf.size

            UIGraphicsBeginImageContextWithOptions(overlaySize, false, UIScreen.main.scale)
            if let ctx = UIGraphicsGetCurrentContext() {
                // та же привязка координат, что и у scene, но в системе self
                ctx.translateBy(x: -sceneRectSelf.origin.x, y: -sceneRectSelf.origin.y)
                
                self.overlayCaptureContainer.layer.render(in: ctx)
            }
            let overlayImage = UIGraphicsGetImageFromCurrentImageContext()
            UIGraphicsEndImageContext()

            guard let overlayImage else {
                return nil
            }

            UIGraphicsBeginImageContextWithOptions(overlaySize, false, UIScreen.main.scale)
            if let ctx = UIGraphicsGetCurrentContext() {
                ctx.translateBy(x: -sceneRectSelf.origin.x, y: -sceneRectSelf.origin.y)
                
                for v in nonSelectedCaptureContainer.subviews {
                    v.layer.sublayerTransform = CATransform3DMakeScale(1.2, 1.2, 1)
                }

                self.nonSelectedCaptureContainer.layer.render(in: ctx)
                
                for v in nonSelectedCaptureContainer.subviews {
                    v.layer.sublayerTransform = CATransform3DIdentity
                }
            }
            let nonSelectedImage = UIGraphicsGetImageFromCurrentImageContext()
            UIGraphicsEndImageContext()

            guard let nonSelectedImage else {
                return nil
            }

            return (sceneImage, overlayImage, nonSelectedImage, sceneRectSelf, viewToSnapshot, sceneRectInWindow)
        }
        
        private func makeCombinedSceneTexture() -> (scene: UIImage, sceneRectInSelf: CGRect)?
        {
            guard let window = self.window else {
                return nil
            }

            let scale = window.screen.scale

            // Центр линзы в координатах window (пока таббар ещё виден)
            let lensCenterInSelf = self.selectionView.center
            let lensCenterInWindow = self.convert(lensCenterInSelf, to: window)

            let lensHalfHeight = CGFloat(self.lensRenderer.baseLensHalfSizePoints.y) // 38
            let margin: CGFloat = 20.0
            let totalHalfHeight = lensHalfHeight + margin

            
            var v: UIView? = backgroundView
            for _ in 0..<3 {
                v = v?.superview
            }
            
            let viewToSnapshot = v!
            
            // Полоска вокруг линзы по всей ширине экрана
            var sceneRectInWindow = CGRect(
                x: viewToSnapshot.bounds.minX,
                y: lensCenterInWindow.y - totalHalfHeight,
                width: viewToSnapshot.bounds.width,
                height: totalHalfHeight * 2.0
            )
            sceneRectInWindow = sceneRectInWindow.intersection(viewToSnapshot.bounds)
            guard !sceneRectInWindow.isEmpty,
                  sceneRectInWindow.width > 0.0,
                  sceneRectInWindow.height > 0.0 else {
                return nil
            }

            let sceneRectSelf = self.convert(sceneRectInWindow, from: window)
            let sceneSize = sceneRectInWindow.size

            UIGraphicsBeginImageContextWithOptions(sceneSize, false, scale)
            if let ctx = UIGraphicsGetCurrentContext() {
                // сдвигаем так, чтобы нужная полоска оказалась в (0,0..sceneSize)
                ctx.translateBy(x: -sceneRectInWindow.origin.x, y: -sceneRectInWindow.origin.y)
                viewToSnapshot.drawHierarchy(in: viewToSnapshot.bounds, afterScreenUpdates: false)
            }
            let sceneImage = UIGraphicsGetImageFromCurrentImageContext()
            UIGraphicsEndImageContext()
            
            guard let sceneImage else {
                return nil
            }
            
            return (sceneImage, sceneRectSelf)
        }
    }
    
    public func makeView() -> View {
        return View(frame: CGRect())
    }
    
    public func update(view: View, availableSize: CGSize, state: EmptyComponentState, environment: Environment<Empty>, transition: ComponentTransition) -> CGSize {
        return view.update(component: self, availableSize: availableSize, state: state, environment: environment, transition: transition)
    }
}

private final class ItemComponent: Component {
    let item: TabBarComponent.Item
    let theme: PresentationTheme
    let isSelected: Bool
    
    init(item: TabBarComponent.Item, theme: PresentationTheme, isSelected: Bool) {
        self.item = item
        self.theme = theme
        self.isSelected = isSelected
    }
    
    static func ==(lhs: ItemComponent, rhs: ItemComponent) -> Bool {
        if lhs.item != rhs.item {
            return false
        }
        if lhs.theme !== rhs.theme {
            return false
        }
        if lhs.isSelected != rhs.isSelected {
            return false
        }
        return true
    }
    
    final class View: UIView {
        let contextContainerView: ContextExtractedContentContainingView
        
        private var imageIcon: ComponentView<Empty>?
        private var animationIcon: ComponentView<Empty>?
        private let title = ComponentView<Empty>()
        private var badge: ComponentView<Empty>?
        
        private var component: ItemComponent?
        private weak var state: EmptyComponentState?
        
        private var setImageListener: Int?
        private var setSelectedImageListener: Int?
        private var setBadgeListener: Int?
        
        override init(frame: CGRect) {
            self.contextContainerView = ContextExtractedContentContainingView()
            
            super.init(frame: frame)
            
            self.addSubview(self.contextContainerView)
        }
        
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }
        
        deinit {
            if let component = self.component {
                if let setImageListener = self.setImageListener {
                    component.item.item.removeSetImageListener(setImageListener)
                }
                if let setSelectedImageListener = self.setSelectedImageListener {
                    component.item.item.removeSetSelectedImageListener(setSelectedImageListener)
                }
                if let setBadgeListener = self.setBadgeListener {
                    component.item.item.removeSetBadgeListener(setBadgeListener)
                }
            }
        }
        
        func playSelectionAnimation() {
            if let animationIconView = self.animationIcon?.view as? LottieComponent.View {
                animationIconView.playOnce()
            }
        }
        
        func update(component: ItemComponent, availableSize: CGSize, state: EmptyComponentState, environment: Environment<Empty>, transition: ComponentTransition) -> CGSize {
            let previousComponent = self.component
            
            if previousComponent?.item.item !== component.item.item {
                if let setImageListener = self.setImageListener {
                    self.component?.item.item.removeSetImageListener(setImageListener)
                }
                if let setSelectedImageListener = self.setSelectedImageListener {
                    self.component?.item.item.removeSetSelectedImageListener(setSelectedImageListener)
                }
                if let setBadgeListener = self.setBadgeListener {
                    self.component?.item.item.removeSetBadgeListener(setBadgeListener)
                }
                self.setImageListener = component.item.item.addSetImageListener { [weak self] _ in
                    guard let self else {
                        return
                    }
                    self.state?.updated(transition: .immediate, isLocal: true)
                }
                self.setSelectedImageListener = component.item.item.addSetSelectedImageListener { [weak self] _ in
                    guard let self else {
                        return
                    }
                    self.state?.updated(transition: .immediate, isLocal: true)
                }
                self.setBadgeListener = UITabBarItem_addSetBadgeListener(component.item.item) { [weak self] _ in
                    guard let self else {
                        return
                    }
                    self.state?.updated(transition: .immediate, isLocal: true)
                }
            }
            
            self.component = component
            self.state = state
            
            if let animationName = component.item.item.animationName {
                if let imageIcon = self.imageIcon {
                    self.imageIcon = nil
                    imageIcon.view?.removeFromSuperview()
                }
                
                let animationIcon: ComponentView<Empty>
                var iconTransition = transition
                if let current = self.animationIcon {
                    animationIcon = current
                } else {
                    iconTransition = iconTransition.withAnimation(.none)
                    animationIcon = ComponentView()
                    self.animationIcon = animationIcon
                }
                
                let iconSize = animationIcon.update(
                    transition: iconTransition,
                    component: AnyComponent(LottieComponent(
                        content: LottieComponent.AppBundleContent(
                            name: animationName
                        ),
                        color: component.isSelected ? component.theme.rootController.tabBar.selectedTextColor : component.theme.rootController.tabBar.textColor,
                        placeholderColor: nil,
                        startingPosition: .end,
                        size: CGSize(width: 48.0, height: 48.0),
                        loop: false
                    )),
                    environment: {},
                    containerSize: CGSize(width: 48.0, height: 48.0)
                )
                let iconFrame = CGRect(origin: CGPoint(x: floor((availableSize.width - iconSize.width) * 0.5), y: -4.0), size: iconSize).offsetBy(dx: component.item.item.animationOffset.x, dy: component.item.item.animationOffset.y)
                if let animationIconView = animationIcon.view {
                    if animationIconView.superview == nil {
                        if let badgeView = self.badge?.view {
                            self.contextContainerView.contentView.insertSubview(animationIconView, belowSubview: badgeView)
                        } else {
                            self.contextContainerView.contentView.addSubview(animationIconView)
                        }
                    }
                    iconTransition.setFrame(view: animationIconView, frame: iconFrame)
                }
            } else {
                if let animationIcon = self.animationIcon {
                    self.animationIcon = nil
                    animationIcon.view?.removeFromSuperview()
                }
                
                let imageIcon: ComponentView<Empty>
                var iconTransition = transition
                if let current = self.imageIcon {
                    imageIcon = current
                } else {
                    iconTransition = iconTransition.withAnimation(.none)
                    imageIcon = ComponentView()
                    self.imageIcon = imageIcon
                }
                
                let iconSize = imageIcon.update(
                    transition: iconTransition,
                    component: AnyComponent(Image(
                        image: component.isSelected ? component.item.item.selectedImage : component.item.item.image,
                        tintColor: nil,
                        contentMode: .center
                    )),
                    environment: {},
                    containerSize: CGSize(width: 100.0, height: 100.0)
                )
                let iconFrame = CGRect(origin: CGPoint(x: floor((availableSize.width - iconSize.width) * 0.5), y: 3.0), size: iconSize)
                if let imageIconView = imageIcon.view {
                    if imageIconView.superview == nil {
                        if let badgeView = self.badge?.view {
                            self.contextContainerView.contentView.insertSubview(imageIconView, belowSubview: badgeView)
                        } else {
                            self.contextContainerView.contentView.addSubview(imageIconView)
                        }
                    }
                    iconTransition.setFrame(view: imageIconView, frame: iconFrame)
                }
            }
            
            let titleSize = self.title.update(
                transition: .immediate,
                component: AnyComponent(MultilineTextComponent(
                    text: .plain(NSAttributedString(string: component.item.item.title ?? " ", font: Font.semibold(10.0), textColor: component.isSelected ? component.theme.rootController.tabBar.selectedTextColor : component.theme.rootController.tabBar.textColor))
                )),
                environment: {},
                containerSize: CGSize(width: availableSize.width, height: 100.0)
            )
            let titleFrame = CGRect(origin: CGPoint(x: floor((availableSize.width - titleSize.width) * 0.5), y: availableSize.height - 8.0 - titleSize.height), size: titleSize)
            if let titleView = self.title.view {
                if titleView.superview == nil {
                    self.contextContainerView.contentView.addSubview(titleView)
                }
                titleView.frame = titleFrame
            }
            
            if let badgeText = component.item.item.badgeValue, !badgeText.isEmpty {
                let badge: ComponentView<Empty>
                var badgeTransition = transition
                if let current = self.badge {
                    badge = current
                } else {
                    badgeTransition = badgeTransition.withAnimation(.none)
                    badge = ComponentView()
                    self.badge = badge
                }
                let badgeSize = badge.update(
                    transition: badgeTransition,
                    component: AnyComponent(TextBadgeComponent(
                        text: badgeText,
                        font: Font.regular(13.0),
                        background: component.theme.rootController.tabBar.badgeBackgroundColor,
                        foreground: component.theme.rootController.tabBar.badgeTextColor,
                        insets: UIEdgeInsets(top: 0.0, left: 6.0, bottom: 1.0, right: 6.0)
                    )),
                    environment: {},
                    containerSize: CGSize(width: 100.0, height: 100.0)
                )
                let contentWidth: CGFloat = 25.0
                let badgeFrame = CGRect(origin: CGPoint(x: floor(availableSize.width / 2.0) + contentWidth - badgeSize.width - 1.0, y: 5.0), size: badgeSize)
                if let badgeView = badge.view {
                    if badgeView.superview == nil {
                        self.contextContainerView.contentView.addSubview(badgeView)
                    }
                    badgeTransition.setFrame(view: badgeView, frame: badgeFrame)
                }
            } else if let badge = self.badge {
                self.badge = nil
                badge.view?.removeFromSuperview()
            }
            
            transition.setFrame(view: self.contextContainerView, frame: CGRect(origin: CGPoint(), size: availableSize))
            transition.setFrame(view: self.contextContainerView.contentView, frame: CGRect(origin: CGPoint(), size: availableSize))
            self.contextContainerView.contentRect = CGRect(origin: CGPoint(), size: availableSize)
            
            return availableSize
        }
    }

    func makeView() -> View {
        return View(frame: CGRect())
    }

    func update(view: View, availableSize: CGSize, state: EmptyComponentState, environment: Environment<Empty>, transition: ComponentTransition) -> CGSize {
        return view.update(component: self, availableSize: availableSize, state: state, environment: environment, transition: transition)
    }
}

final class SnapshotProviderForOverlay {
    private let device: MTLDevice
    var texture: MTLTexture?
    private var pixelBuffer: UnsafeMutableRawPointer?
    private var bytesPerRow: Int = 0
    private var snapshotSize: CGSize = .zero

    init(device: MTLDevice) {
        self.device = device
    }

    func updateSnapshotDrawHierarchy(
        overlayCaptureContainer: UIView,
        tabBarComponentView: TabBarComponent.View,
        region: CGRect,
        scale: CGFloat,
        afterScreenUpdates: Bool,
        zoom: Double
    ) -> MTLTexture? {
        let width  = Int(region.width * scale)
        let height = Int(region.height * scale)
        guard width > 0, height > 0 else { return nil }

        let bpp = 4
        let newBytesPerRow = ((width * bpp + 0xFF) & ~0xFF) // 256-align

        if texture == nil || snapshotSize != region.size || newBytesPerRow != bytesPerRow {
            pixelBuffer?.deallocate()
            pixelBuffer = UnsafeMutableRawPointer.allocate(
                byteCount: newBytesPerRow * height,
                alignment: 0x100
            )
            bytesPerRow = newBytesPerRow
            snapshotSize = region.size

            let desc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm,
                width: width,
                height: height,
                mipmapped: false
            )
            desc.usage = [.shaderRead]
            texture = device.makeTexture(descriptor: desc)
        }

        guard let pixelBuffer, let texture else { return nil }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue
            | CGImageAlphaInfo.premultipliedFirst.rawValue

        memset(pixelBuffer, 0, bytesPerRow * height)
        guard let ctx = CGContext(
            data: pixelBuffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)

        ctx.scaleBy(x: scale, y: scale)

        ctx.translateBy(x: -region.origin.x, y: -region.origin.y)

        UIGraphicsPushContext(ctx)
        
        for v in overlayCaptureContainer.subviews {
            v.layer.sublayerTransform = CATransform3DMakeScale(zoom, zoom, 1)
        }

        overlayCaptureContainer.layer.render(in: ctx)

        for v in overlayCaptureContainer.subviews {
            v.layer.sublayerTransform = CATransform3DIdentity
        }

        UIGraphicsPopContext()

        let r = MTLRegionMake2D(0, 0, width, height)
        texture.replace(region: r, mipmapLevel: 0, withBytes: pixelBuffer, bytesPerRow: bytesPerRow)
        return texture
    }
}

final class SnapshotProvider {
    private let device: MTLDevice
    var texture: MTLTexture?
    private var pixelBuffer: UnsafeMutableRawPointer?
    private var bytesPerRow: Int = 0
    private var snapshotSize: CGSize = .zero

    init(device: MTLDevice) {
        self.device = device
    }

    func updateSnapshotDrawHierarchy(
        from view: UIView,
        tabBarComponentView: TabBarComponent.View,
        region: CGRect,
        scale: CGFloat,
        afterScreenUpdates: Bool,
    ) -> MTLTexture? {
        
        let wasHidden = tabBarComponentView.lensRenderer.mtkView.isHidden
        tabBarComponentView.lensRenderer.mtkView.isHidden = true

        struct ReparentedView {
            weak var view: UIView?
            weak var superview: UIView?
            let indexInSuperview: Int
            let frameInSuperview: CGRect
            let frameInWindow: CGRect
        }
        
        let window = view.window!
        let viewToSnapshot = view

        var reparented: [ReparentedView] = []

        func moveToWindowIfNeeded(_ view: UIView) {
            guard view.window === window,
                  let superview = view.superview
            else {
                return
            }

            let frameInSuperview = view.frame
            let frameInWindow = superview.convert(frameInSuperview, to: window)
            let index = superview.subviews.firstIndex(of: view) ?? superview.subviews.count - 1

            reparented.append(
                ReparentedView(
                    view: view,
                    superview: superview,
                    indexInSuperview: index,
                    frameInSuperview: frameInSuperview,
                    frameInWindow: frameInWindow
                )
            )

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            window.insertSubview(view, aboveSubview: viewToSnapshot)
            view.frame = frameInWindow
            CATransaction.commit()
        }

        UIView.performWithoutAnimation {
            moveToWindowIfNeeded(tabBarComponentView.selectionView)
            moveToWindowIfNeeded(tabBarComponentView.selectionViewCopy)

            for (_, componentView) in tabBarComponentView.itemViews {
                if let v = componentView.view {
                    moveToWindowIfNeeded(v)
                }
            }

            for (_, componentView) in tabBarComponentView.selectedItemViews {
                if let v = componentView.view {
                    moveToWindowIfNeeded(v)
                }
            }

            for (_, componentView) in tabBarComponentView.nonSelectedItemViews {
                if let v = componentView.view {
                    moveToWindowIfNeeded(v)
                }
            }
        }

        let width  = Int(region.width * scale)
        let height = Int(region.height * scale)
        guard width > 0, height > 0 else { return nil }

        let bpp = 4
        let newBytesPerRow = ((width * bpp + 0xFF) & ~0xFF) // 256-align

        if texture == nil || snapshotSize != region.size || newBytesPerRow != bytesPerRow {
            pixelBuffer?.deallocate()
            pixelBuffer = UnsafeMutableRawPointer.allocate(
                byteCount: newBytesPerRow * height,
                alignment: 0x100
            )
            bytesPerRow = newBytesPerRow
            snapshotSize = region.size

            let desc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm,
                width: width,
                height: height,
                mipmapped: false
            )
            desc.usage = [.shaderRead]
            texture = device.makeTexture(descriptor: desc)
        }

        guard let pixelBuffer, let texture else { return nil }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue
            | CGImageAlphaInfo.premultipliedFirst.rawValue

        memset(pixelBuffer, 0, bytesPerRow * height)
        guard let ctx = CGContext(
            data: pixelBuffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)

        ctx.scaleBy(x: scale, y: scale)

        ctx.translateBy(x: -region.origin.x, y: -region.origin.y)

        UIGraphicsPushContext(ctx)
        let ok = view.drawHierarchy(in: view.bounds, afterScreenUpdates: true)
        UIGraphicsPopContext()

        tabBarComponentView.lensRenderer.mtkView.isHidden = wasHidden

        
        UIView.performWithoutAnimation {
            for info in reparented {
                guard
                    let view = info.view,
                    let superview = info.superview
                else { continue }
                
                superview.insertSubview(view, at: info.indexInSuperview)
                view.frame = info.frameInSuperview
            }
        }

        
        guard ok else { return nil }

        let r = MTLRegionMake2D(0, 0, width, height)
        texture.replace(region: r, mipmapLevel: 0, withBytes: pixelBuffer, bytesPerRow: bytesPerRow)
        return texture
    }
}

public final class TabBarLensRenderer: NSObject, MTKViewDelegate {
    let mtkView: MTKView
    weak var tabBarComponentView: TabBarComponent.View?

    private let snapshotProvider: SnapshotProvider
    private let snapshotProviderForOverlay: SnapshotProviderForOverlay

    var layerToRender: CALayer!
    var regionToRender: CGRect!

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipelineState: MTLRenderPipelineState
    private let samplerState: MTLSamplerState
    private let vertexBuffer: MTLBuffer
    
    private var sceneTexture: MTLTexture!
    private var overlayTexture: MTLTexture!
    private var nonSelectedTexture: MTLTexture!

    var refractionStrength: Float = 0.0
    
    var lensCenter = SIMD2<Float>(0.5, 0.5)
    
    
    var baseLensHalfSizePoints = SIMD2<Float>(54.0, 38.0)
    
    private(set) var currentLensHalfSizePoints = SIMD2<Float>(54.0, 38.0)
    
    var lensZoomProgress: Float = 0.0
    var targetLensZoomProgress: Float = 0.0
    var lensAppearMinScale: Float = 0.90

    
    private var prevLensCenter = SIMD2<Float>(0.5, 0.5)
    private var lensVelocityXPoints: Float = 0.0
    private var lastFrameTime: CFTimeInterval? = nil
    private var shapeDeform: Float = 0.0
    private var filteredVelocityX: Float = 0.0
    
    var isDraggingLens = false
    var targetLensCenterX: Float = 0.5
    var fixedLensY: Float = 0.5
    
    
    var currentLensRatioX: CGFloat = 0
    var lensSize: CGSize = CGSize.zero

    
    
    // MARK: - init
    
    override init() {
        guard let device = MTLCreateSystemDefaultDevice() else {
            fatalError("No Metal device")
        }
        self.device = device
        self.snapshotProvider = SnapshotProvider(device: device)
        self.snapshotProviderForOverlay = SnapshotProviderForOverlay(device: device)

        self.mtkView = MTKView(frame: .zero, device: device)
        self.mtkView.colorPixelFormat = .bgra8Unorm
        self.mtkView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        self.mtkView.isPaused = true
        self.mtkView.enableSetNeedsDisplay = false
        self.mtkView.framebufferOnly = true
        self.mtkView.isOpaque = false
        self.mtkView.backgroundColor = .clear

//        self.mtkView.colorPixelFormat = .bgra8Unorm
//        self.mtkView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0) // alpha 0
//        self.mtkView.isOpaque = false
//        self.mtkView.backgroundColor = .clear

//        self.mtkView.clearColor = MTLClearColor(red: 1, green: 0, blue: 0, alpha: 0.5)
//        self.mtkView.backgroundColor = UIColor.red.withAlphaComponent(0.3)
//        self.mtkView.isOpaque = false

        
        self.commandQueue = device.makeCommandQueue()!
        
        // pipeline
//        let library = device.makeDefaultLibrary()!
        
        let options = MTLCompileOptions()
        // options.fastMathEnabled = true
        let library = try! device.makeLibrary(source: ShadersSource.msl, options: options)

        let vertexFunction = library.makeFunction(name: "vertex_main")
        let fragmentFunction = library.makeFunction(name: "fragment_main")
        
        let pipelineDescriptor = MTLRenderPipelineDescriptor()
        pipelineDescriptor.vertexFunction = vertexFunction
        pipelineDescriptor.fragmentFunction = fragmentFunction
        pipelineDescriptor.colorAttachments[0].pixelFormat = self.mtkView.colorPixelFormat
        
        do {
            self.pipelineState = try device.makeRenderPipelineState(descriptor: pipelineDescriptor)
        } catch {
            fatalError("Failed to create pipeline: \(error)")
        }
        
        // fullscreen quad
        struct Vertex {
            var position: SIMD2<Float>
            var uv: SIMD2<Float>
        }
        
        let vertices: [Vertex] = [
            Vertex(position: SIMD2<Float>(-1, -1), uv: SIMD2<Float>(0, 1)),
            Vertex(position: SIMD2<Float>( 1, -1), uv: SIMD2<Float>(1, 1)),
            Vertex(position: SIMD2<Float>(-1,  1), uv: SIMD2<Float>(0, 0)),
            
            Vertex(position: SIMD2<Float>( 1, -1), uv: SIMD2<Float>(1, 1)),
            Vertex(position: SIMD2<Float>( 1,  1), uv: SIMD2<Float>(1, 0)),
            Vertex(position: SIMD2<Float>(-1,  1), uv: SIMD2<Float>(0, 0)),
        ]
        
        self.vertexBuffer = device.makeBuffer(bytes: vertices,
                                              length: MemoryLayout<Vertex>.stride * vertices.count,
                                              options: [])!
        
        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.mipFilter = .linear
        samplerDescriptor.sAddressMode = .clampToEdge
        samplerDescriptor.tAddressMode = .clampToEdge
        self.samplerState = device.makeSamplerState(descriptor: samplerDescriptor)!
        
        super.init()
        
        self.mtkView.delegate = self
        self.mtkView.preferredFramesPerSecond = 60
    }

    // MARK: - Public API
    
    var rectInSelf: CGRect!
    var rectInWindow: CGRect!
    func setTextures(scene: UIImage, overlay: UIImage, nonSelected: UIImage, viewToSnapshot: UIView, rectInWindow: CGRect, rectInSelf: CGRect) {
        self.rectInSelf = rectInSelf
        self.rectInWindow = rectInWindow

//        guard let tabBarComponentView else { return }
        guard let sceneCG = scene.cgImage else {
            print("scene.cgImage == nil, size =", scene.size)
            return
        }
        guard let overlayCG = overlay.cgImage else {
            print("overlay.cgImage == nil, size =", overlay.size)
            return
        }
        guard let nonSelectedCG = nonSelected.cgImage else {
            print("nonSelected.cgImage == nil, size =", nonSelected.size)
            return
        }
        
        let loader = MTKTextureLoader(device: device)
        do {
            let opts: [MTKTextureLoader.Option : Any] = [
                .SRGB   : false as NSNumber,
                .origin : MTKTextureLoader.Origin.topLeft.rawValue
            ]
            
            sceneTexture       = try loader.newTexture(cgImage: sceneCG,       options: opts)
            // overlayTexture     = try loader.newTexture(cgImage: overlayCG,     options: opts)
            _ = overlayCG
            overlayTexture = snapshotProviderForOverlay.updateSnapshotDrawHierarchy(
                overlayCaptureContainer: tabBarComponentView!.overlayCaptureContainer,
                tabBarComponentView: tabBarComponentView!,
                region: rectInSelf,
                scale: UIScreenScale,
                afterScreenUpdates: false,
                zoom: 1
            )

            
            nonSelectedTexture = try loader.newTexture(cgImage: nonSelectedCG, options: opts)
        } catch {
            sceneTexture       = nil
            overlayTexture     = nil
            nonSelectedTexture = nil
        }
    }
    
    public func updateScene() {
        sceneTexture = snapshotProvider.updateSnapshotDrawHierarchy(
            from: tabBarComponentView!.tabBarControllerView,
            tabBarComponentView: tabBarComponentView!,
            region: rectInWindow,
            scale: UIScreenScale,
            afterScreenUpdates: false
        )
    }

    func updateOverlay(zoom: Double) {
        overlayTexture = snapshotProviderForOverlay.updateSnapshotDrawHierarchy(
            overlayCaptureContainer: tabBarComponentView!.overlayCaptureContainer,
            tabBarComponentView: tabBarComponentView!,
            region: rectInSelf,
            scale: UIScreenScale,
            afterScreenUpdates: false,
            zoom: zoom
        )
   }

    func start() {
        lastFrameTime = nil
        mtkView.isPaused = false
    }
    
    func stop() {
        mtkView.isPaused = true
    }
    
    // MARK: - MTKViewDelegate
    
    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        // noop
    }
    
    public func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let renderPass = view.currentRenderPassDescriptor,
              sceneTexture != nil,
              overlayTexture != nil,
              nonSelectedTexture != nil else {
            return
        }

        let commandBuffer = commandQueue.makeCommandBuffer()!
        let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass)!
        encoder.setRenderPipelineState(pipelineState)
        
        encoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
        
        encoder.setFragmentTexture(sceneTexture, index: 0)
        encoder.setFragmentTexture(overlayTexture, index: 1)
        encoder.setFragmentTexture(nonSelectedTexture, index: 2)
        encoder.setFragmentSamplerState(samplerState, index: 0)
        
        var strength = refractionStrength
        encoder.setFragmentBytes(&strength,
                                 length: MemoryLayout<Float>.size,
                                 index: 1)
        
        var center = lensCenter
        center.x = Float(currentLensRatioX)
        encoder.setFragmentBytes(&center,
                                 length: MemoryLayout<SIMD2<Float>>.size,
                                 index: 2)
        
        var viewSize = SIMD2<Float>(Float(view.bounds.width), Float(view.bounds.height))
        encoder.setFragmentBytes(&viewSize,
                                 length: MemoryLayout<SIMD2<Float>>.size,
                                 index: 3)
        
        var halfSize = SIMD2<Float>(
            Float(lensSize.width/2),
            Float(lensSize.height/2)
        )

        encoder.setFragmentBytes(&halfSize,
                                 length: MemoryLayout<SIMD2<Float>>.size,
                                 index: 4)

        var zoomProgress = lensZoomProgress
        encoder.setFragmentBytes(&zoomProgress,
                                 length: MemoryLayout<Float>.size,
                                 index: 5)

        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
        encoder.endEncoding()
        
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}

enum ShadersSource {
    static let msl = """
    #include <metal_stdlib>
    using namespace metal;

    struct VertexIn {
        float2 position;
        float2 uv;
    };

    struct VertexOut {
        float4 position [[position]];
        float2 uv;
    };

    vertex VertexOut vertex_main(const device VertexIn *vertices [[buffer(0)]],
                                 unsigned int           vid      [[vertex_id]])
    {
        VertexOut out;
        out.position = float4(vertices[vid].position, 0.0, 1.0);
        out.uv       = vertices[vid].uv;
        return out;
    }

    float sdRoundRect(float2 p, float2 halfSize, float r)
    {
        float2 q = abs(p) - (halfSize - float2(halfSize.y));
        return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    }

    float2 sdRoundRectNormal(float2 p, float2 halfSize, float r)
    {
        const float eps = 0.5;
        float dx = sdRoundRect(p + float2(eps, 0.0), halfSize, r)
                 - sdRoundRect(p - float2(eps, 0.0), halfSize, r);
        float dy = sdRoundRect(p + float2(0.0, eps), halfSize, r)
                 - sdRoundRect(p - float2(0.0, eps), halfSize, r);

        float2 g   = float2(dx, dy);
        float  lenG = length(g);
        if (lenG < 1e-5) {
            return float2(0.0, 1.0);
        }
        return g / lenG;
    }

    float rand(float2 co)
    {
        float2 k = float2(12.9898, 78.233);
        float  t = dot(co, k);
        return fract(sin(t) * 43758.5453123);
    }

    inline float3 sampleCombinedColor(texture2d<float> sceneTex,
                                      texture2d<float> overlayTex,
                                      texture2d<float> nonSelectedTex,
                                      sampler          sceneSampler,
                                      float2           sceneUV,
                                      float2           overlayUV,
                                      float            overlayVisibility,
                                      float            nonSelectedVisibility)
    {
        sceneUV   = clamp(sceneUV,   float2(0.0), float2(1.0));
        overlayUV = clamp(overlayUV, float2(0.0), float2(1.0));

        float3 sceneColor = sceneTex.sample(sceneSampler, sceneUV).rgb;

        float4 overlaySample    = overlayTex.sample(sceneSampler, overlayUV);
        float3 overlayRGBPremul = overlaySample.rgb * overlayVisibility;
        float  overlayAlpha     = overlaySample.a   * overlayVisibility;

        float4 nonSelSample    = nonSelectedTex.sample(sceneSampler, overlayUV);
        float3 nonSelRGBPremul = nonSelSample.rgb * nonSelectedVisibility;
        float  nonSelAlpha     = nonSelSample.a   * nonSelectedVisibility;

        float3 outColor = sceneColor;
        outColor = outColor * (1.0 - nonSelAlpha) + nonSelRGBPremul;
        outColor = outColor * (1.0 - overlayAlpha) + overlayRGBPremul;
        return outColor;
    }

    fragment float4 fragment_main(VertexOut        in                 [[stage_in]],
                                  texture2d<float> sceneTex           [[texture(0)]],
                                  texture2d<float> overlayTex         [[texture(1)]],
                                  texture2d<float> nonSelectedTex     [[texture(2)]],
                                  sampler          sceneSampler       [[sampler(0)]],
                                  constant float  &refractionStrength [[buffer(1)]],
                                  constant float2 &lensCenter         [[buffer(2)]],
                                  constant float2 &viewSize           [[buffer(3)]],
                                  constant float2 &lensHalfSizePts    [[buffer(4)]],
                                  constant float  &lensZoomProgress   [[buffer(5)]])  // ⬅️ НОВОЕ
    {
        float2 dirUV  = in.uv - lensCenter;
        float2 dirPts = float2(dirUV.x * viewSize.x, dirUV.y * viewSize.y);

        float2 sceneUV   = in.uv;
        float2 overlayUV = in.uv;

        float cornerRadius = lensHalfSizePts.y;
        float sd = sdRoundRect(dirPts, lensHalfSizePts, cornerRadius);
        bool  inLens   = (sd <= 0.0);
        float lensMask = smoothstep(0.0, -1.0, sd);  // 1 внутри, 0 снаружи
        float progress = clamp(lensZoomProgress, 0.0, 1.0);

        float rimWidth     = 10.0;
        float stretchWidth = 12.6;
        bool  inStretch    = (sd <= 0.0 && sd >= -stretchWidth);

        float2 n = sdRoundRectNormal(dirPts, lensHalfSizePts, cornerRadius);

        if (inStretch) {
            float2 pOrig;
            pOrig.x = (overlayUV.x - lensCenter.x) * viewSize.x;
            pOrig.y = (overlayUV.y - lensCenter.y) * viewSize.y;

            float reflDepth = rimWidth * 1.2;
            float2 pPull = dirPts - n * reflDepth;

            float vStretch = clamp((sd + stretchWidth) / stretchWidth, 0.0, 1.0);

            float warpStrength = 1.0;
            float w = warpStrength * pow(vStretch, 1.5);
            w = clamp(w, 0.0, 1.0);
            
            w *= progress;

            float2 pWarp = mix(pOrig, pPull, w);

            overlayUV.x = lensCenter.x + pWarp.x / viewSize.x;
            overlayUV.y = lensCenter.y + pWarp.y / viewSize.y;
        }

        overlayUV = clamp(overlayUV, float2(0.0), float2(1.0));

    //    float overlayVisibility = 1.0;
        float overlayVisibility      = lensMask;         // selected: внутри
        float nonSelectedVisibility  = 1.0 - lensMask;   // nonSelected: снаружи

        float3 combined = sampleCombinedColor(sceneTex,
                                              overlayTex,
                                              nonSelectedTex,
                                              sceneSampler,
                                              sceneUV,
                                              overlayUV,
                                              overlayVisibility,
                                              nonSelectedVisibility);

        if (inLens) {
            float zoomBase      = 101.0 / 90.0;
            float zoomEdgeWidth = 7.0;

            float zoomEdgeT      = clamp((sd + zoomEdgeWidth) / zoomEdgeWidth, 0.0, 1.0);
            float zoomEdgeFactor = zoomEdgeT * zoomEdgeT;

            // "радиальный" зум, как у тебя было
            float zoomRadial = mix(zoomBase, zoomBase * 0.6, zoomEdgeFactor);

    //        float progress = clamp(lensZoomProgress, 0.0, 1.0);
            float zoom = mix(1.0, zoomRadial, progress);

            float2 localUV = in.uv - lensCenter;
            localUV *= zoom;
            float2 zoomedSceneUV = clamp(lensCenter + localUV, float2(0.0), float2(1.0));

            float3 combinedNoCA = sampleCombinedColor(sceneTex,
                                                      overlayTex,
                                                      nonSelectedTex,
                                                      sceneSampler,
                                                      zoomedSceneUV,
                                                      overlayUV,
                                                      overlayVisibility,
                                                      nonSelectedVisibility);

            float2 caDirScene = float2(0.0);
            float  lenDirUV   = length(dirUV);
            if (lenDirUV > 0.0) {
                caDirScene = dirUV / lenDirUV;
            }

    //        float caEdgeWidth = 10.0; // зона, где растёт CA, в поинтах
    //        // sd = -caEdgeWidth -> 0, sd = 0 -> 1
    //        float tCA = clamp((sd + caEdgeWidth) / caEdgeWidth, 0.0, 1.0);
    //
    //        float maxCAScene = 0.01;
    //        float caStrength = maxCAScene * tCA * tCA;
    //        float2 caOffsetScene = caDirScene * caStrength;

            float caEdgeWidth = 10.0;
            float tCA = clamp((sd + caEdgeWidth) / caEdgeWidth, 0.0, 1.0);

            float maxCASceneVert  = 0.025;
            float maxCASceneHoriz = 0.025;

            float vertWeight  = fabs(n.x);
            float horizWeight = fabs(n.y);

            float maxCASceneLocal = vertWeight * maxCASceneVert +
                                    horizWeight * maxCASceneHoriz;

            float caStrength = maxCASceneLocal * tCA * tCA;
            
    //        caStrength *= progress;

            float2 caOffsetScene = caDirScene * caStrength;

            float3 caCombinedColor = float3(0.0);
            float3 weight          = float3(0.0);

            // 1) Red
            {
                float  s = -1.0;
                float2 uvScene   = clamp(zoomedSceneUV + caOffsetScene * s, float2(0.0), float2(1.0));
                float2 uvOverlay = clamp(overlayUV      + caOffsetScene * s, float2(0.0), float2(1.0));
                float3 c = sampleCombinedColor(sceneTex, overlayTex, nonSelectedTex,
                                               sceneSampler,
                                               uvScene, uvOverlay,
                                               overlayVisibility, nonSelectedVisibility);
                float3 band = float3(1.0, 0.0, 0.0);
                caCombinedColor += c * band;
                weight          += band;
            }
            // 2) orange
            {
                float  s = -0.66;
                float2 uvScene   = clamp(zoomedSceneUV + caOffsetScene * s, float2(0.0), float2(1.0));
                float2 uvOverlay = clamp(overlayUV      + caOffsetScene * s, float2(0.0), float2(1.0));
                float3 c = sampleCombinedColor(sceneTex, overlayTex, nonSelectedTex,
                                               sceneSampler,
                                               uvScene, uvOverlay,
                                               overlayVisibility, nonSelectedVisibility);
                float3 band = float3(1.0, 0.5, 0.0);
                caCombinedColor += c * band;
                weight          += band;
            }
            // 3) yellow
            {
                float  s = -0.33;
                float2 uvScene   = clamp(zoomedSceneUV + caOffsetScene * s, float2(0.0), float2(1.0));
                float2 uvOverlay = clamp(overlayUV      + caOffsetScene * s, float2(0.0), float2(1.0));
                float3 c = sampleCombinedColor(sceneTex, overlayTex, nonSelectedTex,
                                               sceneSampler,
                                               uvScene, uvOverlay,
                                               overlayVisibility, nonSelectedVisibility);
                float3 band = float3(1.0, 1.0, 0.0);
                caCombinedColor += c * band;
                weight          += band;
            }
            // 4) green
            {
                float  s = 0.0;
                float2 uvScene   = clamp(zoomedSceneUV + caOffsetScene * s, float2(0.0), float2(1.0));
                float2 uvOverlay = clamp(overlayUV      + caOffsetScene * s, float2(0.0), float2(1.0));
                float3 c = sampleCombinedColor(sceneTex, overlayTex, nonSelectedTex,
                                               sceneSampler,
                                               uvScene, uvOverlay,
                                               overlayVisibility, nonSelectedVisibility);
                float3 band = float3(0.0, 1.0, 0.0);
                caCombinedColor += c * band;
                weight          += band;
            }
            // 5) light blue
            {
                float  s = 0.33;
                float2 uvScene   = clamp(zoomedSceneUV + caOffsetScene * s, float2(0.0), float2(1.0));
                float2 uvOverlay = clamp(overlayUV      + caOffsetScene * s, float2(0.0), float2(1.0));
                float3 c = sampleCombinedColor(sceneTex, overlayTex, nonSelectedTex,
                                               sceneSampler,
                                               uvScene, uvOverlay,
                                               overlayVisibility, nonSelectedVisibility);
                float3 band = float3(0.0, 1.0, 1.0);
                caCombinedColor += c * band;
                weight          += band;
            }
            // 6) blue
            {
                float  s = 0.66;
                float2 uvScene   = clamp(zoomedSceneUV + caOffsetScene * s, float2(0.0), float2(1.0));
                float2 uvOverlay = clamp(overlayUV      + caOffsetScene * s, float2(0.0), float2(1.0));
                float3 c = sampleCombinedColor(sceneTex, overlayTex, nonSelectedTex,
                                               sceneSampler,
                                               uvScene, uvOverlay,
                                               overlayVisibility, nonSelectedVisibility);
                float3 band = float3(0.0, 0.4, 1.0);
                caCombinedColor += c * band;
                weight          += band;
            }
            // 7) violet
            {
                float  s = 1.0;
                float2 uvScene   = clamp(zoomedSceneUV + caOffsetScene * s, float2(0.0), float2(1.0));
                float2 uvOverlay = clamp(overlayUV      + caOffsetScene * s, float2(0.0), float2(1.0));
                float3 c = sampleCombinedColor(sceneTex, overlayTex, nonSelectedTex,
                                               sceneSampler,
                                               uvScene, uvOverlay,
                                               overlayVisibility, nonSelectedVisibility);
                float3 band = float3(0.6, 0.0, 1.0);
                caCombinedColor += c * band;
                weight          += band;
            }

            weight = max(weight, float3(1e-3));
            caCombinedColor /= weight;

            combined = mix(combinedNoCA, caCombinedColor, lensMask);
        }

    //    return float4(combined, 1.0);
        
        float outA = saturate(lensMask);

        // premultiplied alpha: rgb * a
        float3 outRGB = combined * outA;

        return float4(outRGB, outA);

    }

    """
}
