import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import ComponentFlow
import TelegramCore
import TelegramPresentationData
import PresentationDataUtils
import ContextUI
import AvatarNode
import EmojiStatusComponent
import AccountContext

public final class AccountPeerContextItem: ContextMenuCustomItem {
    let context: AccountContext
    let account: Account
    let peer: EnginePeer
    // OwpenGram: the account the app is on, marked with a check (Android's selected account in its switcher).
    let isCurrent: Bool
    let action: (ContextControllerProtocol, @escaping (ContextMenuActionResult) -> Void) -> Void
    
    public  init(context: AccountContext, account: Account, peer: EnginePeer, isCurrent: Bool = false, action: @escaping (ContextControllerProtocol, @escaping (ContextMenuActionResult) -> Void) -> Void) {
        self.context = context
        self.account = account
        self.peer = peer
        self.isCurrent = isCurrent
        self.action = action
    }
    
    public func node(presentationData: PresentationData, getController: @escaping () -> ContextControllerProtocol?, actionSelected: @escaping (ContextMenuActionResult) -> Void) -> ContextMenuCustomNode {
        return AccountPeerContextItemNode(presentationData: presentationData, item: self, getController: getController, actionSelected: actionSelected)
    }
}

private final class AccountPeerContextItemNode: ASDisplayNode, ContextMenuCustomNode {
    private let item: AccountPeerContextItem
    private let presentationData: PresentationData
    private let getController: () -> ContextControllerProtocol?
    private let actionSelected: (ContextMenuActionResult) -> Void
    
    private let buttonNode: HighlightTrackingButtonNode
    private let textClippingNode: ASDisplayNode
    private let textFadeMaskLayer: SimpleGradientLayer
    private let textNode: ImmediateTextNode
    private let avatarNode: AvatarNode
    private let emojiStatusView: ComponentView<Empty>
    // OwpenGram: the current account's check, at the trailing edge.
    private let checkNode: ASImageNode?
    // OwpenGram: the row's own account's engine, for its emoji status.
    private lazy var rowEngine: TelegramEngine = TelegramEngine(account: self.item.account)

    init(presentationData: PresentationData, item: AccountPeerContextItem, getController: @escaping () -> ContextControllerProtocol?, actionSelected: @escaping (ContextMenuActionResult) -> Void) {
        self.item = item
        self.presentationData = presentationData
        self.getController = getController
        self.actionSelected = actionSelected
        
        let textFont = Font.regular(presentationData.listsFontSize.baseDisplaySize * 17.0 / 17.0)
        
        self.textNode = ImmediateTextNode()
        self.textNode.isAccessibilityElement = false
        self.textNode.isUserInteractionEnabled = false
        self.textNode.displaysAsynchronously = false
        let peerTitle = item.peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
        self.textNode.attributedText = NSAttributedString(string: peerTitle, font: textFont, textColor: presentationData.theme.contextMenu.primaryColor)
        self.textNode.maximumNumberOfLines = 1
        
        self.textClippingNode = ASDisplayNode()
        self.textClippingNode.isUserInteractionEnabled = false
        self.textClippingNode.clipsToBounds = true
        
        self.textFadeMaskLayer = SimpleGradientLayer()
        self.textFadeMaskLayer.colors = AccountPeerContextItemTitleLayout.fadeAlphas.map { UIColor(white: 0.0, alpha: $0).cgColor }
        self.textFadeMaskLayer.locations = AccountPeerContextItemTitleLayout.fadeLocations.map { NSNumber(value: Double($0)) }
        
        self.avatarNode = AvatarNode(font: avatarPlaceholderFont(size: 14.0))
        
        self.emojiStatusView = ComponentView<Empty>()
        
        if item.isCurrent {
            let checkNode = ASImageNode()
            checkNode.isUserInteractionEnabled = false
            checkNode.displaysAsynchronously = false
            checkNode.image = generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Check"), color: presentationData.theme.contextMenu.primaryColor)
            self.checkNode = checkNode
        } else {
            self.checkNode = nil
        }
        
        self.buttonNode = HighlightTrackingButtonNode()
        self.buttonNode.isAccessibilityElement = true
        self.buttonNode.accessibilityLabel = peerTitle
        if item.isCurrent {
            self.buttonNode.accessibilityTraits = [.button, .selected]
        }
        
        super.init()
        
        self.textClippingNode.addSubnode(self.textNode)
        self.addSubnode(self.textClippingNode)
        self.addSubnode(self.avatarNode)
        if let checkNode = self.checkNode {
            self.addSubnode(checkNode)
        }
        self.addSubnode(self.buttonNode)
        
        self.buttonNode.addTarget(self, action: #selector(self.buttonPressed), forControlEvents: .touchUpInside)
    }

    func updateLayout(constrainedWidth: CGFloat, constrainedHeight: CGFloat) -> (CGSize, (CGSize, ContainedViewLayoutTransition) -> Void) {
        let sideInset: CGFloat = 18.0
        let iconSideInset: CGFloat = 20.0
        let verticalInset: CGFloat = 11.0
        
        let iconSize = CGSize(width: 28.0, height: 28.0)
        
        let standardIconWidth: CGFloat = 32.0
        var rightTextInset: CGFloat = sideInset
        if !iconSize.width.isZero {
            rightTextInset = max(iconSize.width, standardIconWidth) + iconSideInset + sideInset - 12.0
        }
        
        self.avatarNode.setPeer(context: self.item.context, account: self.item.account, theme: self.presentationData.theme, peer: self.item.peer)
        
        var iconContent: EmojiStatusComponent.Content?
        if case let .user(user) = self.item.peer {
            if let emojiStatus = user.emojiStatus {
                iconContent = .animation(content: .customEmoji(fileId: emojiStatus.fileId), size: CGSize(width: 28.0, height: 28.0), placeholderColor: self.presentationData.theme.list.mediaPlaceholderColor, themeColor: self.presentationData.theme.list.itemAccentColor, loopMode: .forever)
            } else if user.isPremium {
                iconContent = .premium(color: self.presentationData.theme.list.itemAccentColor)
            }
        } else if case let .channel(channel) = self.item.peer {
            if let emojiStatus = channel.emojiStatus {
                iconContent = .animation(content: .customEmoji(fileId: emojiStatus.fileId), size: CGSize(width: 28.0, height: 28.0), placeholderColor: self.presentationData.theme.list.mediaPlaceholderColor, themeColor: self.presentationData.theme.list.itemAccentColor, loopMode: .forever)
            }
        }
        // OwpenGram: a verified account shows the check, as its row in Settings does (ItemListPeerItem: the check
        // takes the emoji status' or Premium star's place, in the list's check colours).
        if self.item.peer.isVerified {
            iconContent = .verified(fillColor: self.presentationData.theme.list.itemCheckColors.fillColor, foregroundColor: self.presentationData.theme.list.itemCheckColors.foregroundColor, sizeType: .compact)
        }
        // The badge (emoji status or Premium star) follows the name, so its width is kept out of the name's.
        if iconContent != nil {
            rightTextInset += 32.0
        }
        // OwpenGram: room for the current account's check after the name and its badge.
        let checkSize = self.checkNode?.image?.size ?? CGSize()
        if self.checkNode != nil {
            rightTextInset += max(checkSize.width, 24.0) + 8.0
        }
        
        // A name that does not fit is not truncated: it is laid out in full and fades out (AccountPeerContextItemTitleLayout).
        let textLayout = self.textNode.updateLayoutFullInfo(CGSize(width: 10000.0, height: .greatestFiniteMagnitude))
        let textSize = textLayout.size
        let textIsRTL = textLayout.trailingLineIsRTL
        let textWidth = min(textSize.width, constrainedWidth - sideInset - rightTextInset)
        
        return (CGSize(width: textWidth + sideInset + rightTextInset, height: verticalInset * 2.0 + textSize.height), { size, transition in
            var emojiStatusSize: CGSize?
            if let iconContent {
                // OwpenGram: the row's emoji status is a document of the row's account and its server: it is resolved
                // and loaded through that account (its postbox and network), not the current one. Through the current
                // account another server's id resolves to nothing, and the status of every other account stayed empty.
                let rowAccount = self.item.account
                let rowEngine = self.rowEngine
                emojiStatusSize = self.emojiStatusView.update(
                    transition: .immediate,
                    component: AnyComponent(EmojiStatusComponent(
                        postbox: rowAccount.postbox,
                        energyUsageSettings: self.item.context.sharedContext.energyUsageSettings,
                        resolveInlineStickers: { fileIds in
                            return rowEngine.stickers.resolveInlineStickers(fileIds: fileIds)
                        },
                        animationCache: self.item.context.animationCache,
                        animationRenderer: self.item.context.animationRenderer,
                        content: iconContent,
                        isVisibleForAnimations: true,
                        action: nil
                    )),
                    environment: {},
                    containerSize: CGSize(width: 24.0, height: 24.0)
                )
            }
            
            let verticalOrigin = floor((size.height - textSize.height) / 2.0)
            let titleLayout = AccountPeerContextItemTitleLayout(
                textOrigin: CGPoint(x: iconSideInset + 40.0, y: verticalOrigin),
                availableWidth: size.width - sideInset - rightTextInset,
                textSize: textSize,
                isRTL: textIsRTL,
                badgeSize: emojiStatusSize
            )
            transition.updateFrameAdditive(node: self.textClippingNode, frame: titleLayout.clipFrame)
            transition.updateFrameAdditive(node: self.textNode, frame: titleLayout.textFrame)
            
            if let fade = titleLayout.fade {
                let clipBounds = CGRect(origin: CGPoint(), size: titleLayout.clipFrame.size)
                self.textFadeMaskLayer.startPoint = CGPoint(x: fade.startX / clipBounds.width, y: 0.5)
                self.textFadeMaskLayer.endPoint = CGPoint(x: fade.endX / clipBounds.width, y: 0.5)
                if self.textClippingNode.layer.mask !== self.textFadeMaskLayer {
                    self.textFadeMaskLayer.frame = clipBounds
                    self.textClippingNode.layer.mask = self.textFadeMaskLayer
                } else {
                    transition.updateFrame(layer: self.textFadeMaskLayer, frame: clipBounds)
                }
            } else if self.textClippingNode.layer.mask != nil {
                self.textClippingNode.layer.mask = nil
            }
            
            if let badgeFrame = titleLayout.badgeFrame {
                if let view = self.emojiStatusView.view {
                    if view.superview == nil {
                        self.view.addSubview(view)
                    }
                    transition.updateFrame(view: view, frame: badgeFrame)
                }
            }
            
            if let checkNode = self.checkNode {
                transition.updateFrame(node: checkNode, frame: CGRect(origin: CGPoint(x: size.width - sideInset - checkSize.width, y: floor((size.height - checkSize.height) / 2.0)), size: checkSize))
            }
            
            transition.updateFrame(node: self.avatarNode, frame: CGRect(origin: CGPoint(x: iconSideInset + floor((standardIconWidth - iconSize.width) / 2.0), y: floor((size.height - iconSize.height) / 2.0)), size: iconSize))
            
            transition.updateFrame(node: self.buttonNode, frame: CGRect(origin: CGPoint(x: 0.0, y: 0.0), size: CGSize(width: size.width, height: size.height)))
        })
    }
    
    func updateTheme(presentationData: PresentationData) {
        if let attributedText = self.textNode.attributedText {
            let updatedAttributedText = NSMutableAttributedString(attributedString: attributedText)
            updatedAttributedText.addAttribute(.foregroundColor, value: presentationData.theme.contextMenu.primaryColor.cgColor, range: NSRange(location: 0, length: updatedAttributedText.length))
            self.textNode.attributedText = updatedAttributedText
        }
        if let checkNode = self.checkNode {
            checkNode.image = generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Check"), color: presentationData.theme.contextMenu.primaryColor)
        }
    }
    
    @objc private func buttonPressed() {
        self.performAction()
    }
    
    func canBeHighlighted() -> Bool {
        return true
    }
    
    func setIsHighlighted(_ value: Bool) {
    }
    
    func updateIsHighlighted(isHighlighted: Bool) {
        self.setIsHighlighted(isHighlighted)
    }
    
    func performAction() {
        guard let controller = self.getController() else {
            return
        }
        self.item.action(controller, { [weak self] result in
            self?.actionSelected(result)
        })
    }
}
