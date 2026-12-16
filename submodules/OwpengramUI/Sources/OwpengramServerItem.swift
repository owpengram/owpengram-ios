import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramPresentationData
import ItemListUI

// OwpenGram: one server in the server picker, like Android `ServerSelectFragment`'s cards: the server's icon, name,
// address and live status, with a Join button that signs in there at once. A tap on the rest of the card opens the
// server's details (description, remove).
final class OwpengramServerItem: ListViewItem, ItemListItem {
    let presentationData: ItemListPresentationData
    let icon: UIImage?
    let title: String
    let address: String
    let ping: OwpengramPingState?
    let joinTitle: String
    let sectionId: ItemListSectionId
    let open: () -> Void
    let join: () -> Void

    init(presentationData: ItemListPresentationData, icon: UIImage?, title: String, address: String, ping: OwpengramPingState?, joinTitle: String, sectionId: ItemListSectionId, open: @escaping () -> Void, join: @escaping () -> Void) {
        self.presentationData = presentationData
        self.icon = icon
        self.title = title
        self.address = address
        self.ping = ping
        self.joinTitle = joinTitle
        self.sectionId = sectionId
        self.open = open
        self.join = join
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        async {
            let node = OwpengramServerItemNode()
            let (layout, apply) = node.asyncLayout()(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))
            node.contentSize = layout.contentSize
            node.insets = layout.insets
            Queue.mainQueue().async {
                completion(node, {
                    return (nil, { _ in apply() })
                })
            }
        }
    }

    func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            if let nodeValue = node() as? OwpengramServerItemNode {
                let makeLayout = nodeValue.asyncLayout()
                async {
                    let (layout, apply) = makeLayout(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))
                    Queue.mainQueue().async {
                        completion(layout, { _ in
                            apply()
                        })
                    }
                }
            }
        }
    }

    var selectable: Bool = true

    func selected(listView: ListView) {
        listView.clearHighlightAnimated(true)
        self.open()
    }
}

/// The status line under a server's address: "Online · 35 ms" in green, "Offline" in red, "Checking…" while pinging.
func owpengramPingStatus(_ ping: OwpengramPingState?, theme: PresentationTheme) -> (String, UIColor) {
    switch ping {
    case let .online(ms):
        return ("Online · \(ms) ms", owpengramOnlineColor)
    case .offline:
        return ("Offline", theme.list.itemDestructiveColor)
    case .pending, .none:
        return ("Checking…", theme.list.itemSecondaryTextColor)
    }
}

final class OwpengramServerItemNode: ListViewItemNode {
    private let backgroundNode: ASDisplayNode
    private let maskNode: ASImageNode
    private let topStripeNode: ASDisplayNode
    private let bottomStripeNode: ASDisplayNode
    private let highlightedBackgroundNode: ASDisplayNode

    private let iconNode: ASImageNode
    private let titleNode: TextNode
    private let addressNode: TextNode
    private let statusDotNode: ASImageNode
    private let statusNode: TextNode
    private let joinButton: HighlightableButtonNode

    private let activateArea: AccessibilityAreaNode

    private var item: OwpengramServerItem?

    static let iconSide: CGFloat = 46.0

    init() {
        self.backgroundNode = ASDisplayNode()
        self.backgroundNode.isLayerBacked = true
        self.maskNode = ASImageNode()
        self.topStripeNode = ASDisplayNode()
        self.topStripeNode.isLayerBacked = true
        self.bottomStripeNode = ASDisplayNode()
        self.bottomStripeNode.isLayerBacked = true
        self.highlightedBackgroundNode = ASDisplayNode()
        self.highlightedBackgroundNode.isLayerBacked = true

        self.iconNode = ASImageNode()
        self.iconNode.isLayerBacked = true
        self.iconNode.displaysAsynchronously = false

        self.titleNode = TextNode()
        self.titleNode.isUserInteractionEnabled = false
        self.addressNode = TextNode()
        self.addressNode.isUserInteractionEnabled = false
        self.statusNode = TextNode()
        self.statusNode.isUserInteractionEnabled = false
        self.statusDotNode = ASImageNode()
        self.statusDotNode.isLayerBacked = true
        self.statusDotNode.displaysAsynchronously = false

        self.joinButton = HighlightableButtonNode()

        self.activateArea = AccessibilityAreaNode()

        super.init(layerBacked: false)

        self.addSubnode(self.iconNode)
        self.addSubnode(self.titleNode)
        self.addSubnode(self.addressNode)
        self.addSubnode(self.statusDotNode)
        self.addSubnode(self.statusNode)
        self.addSubnode(self.activateArea)
        self.addSubnode(self.joinButton)

        self.joinButton.addTarget(self, action: #selector(self.joinPressed), forControlEvents: .touchUpInside)
    }

    @objc private func joinPressed() {
        self.item?.join()
    }

    func asyncLayout() -> (_ item: OwpengramServerItem, _ params: ListViewItemLayoutParams, _ neighbors: ItemListNeighbors) -> (ListViewItemNodeLayout, () -> Void) {
        let makeTitleLayout = TextNode.asyncLayout(self.titleNode)
        let makeAddressLayout = TextNode.asyncLayout(self.addressNode)
        let makeStatusLayout = TextNode.asyncLayout(self.statusNode)
        let currentItem = self.item

        return { [weak self] item, params, neighbors in
            let theme = item.presentationData.theme
            let fontSize = item.presentationData.fontSize.itemListBaseFontSize
            let themeUpdated = currentItem?.presentationData.theme !== theme

            let iconSide = OwpengramServerItemNode.iconSide
            let leftInset = params.leftInset + 16.0
            let textLeft = leftInset + iconSide + 14.0

            let joinFont = Font.semibold(floor(fontSize * 15.0 / 17.0))
            let joinTitleSize = NSAttributedString(string: item.joinTitle, font: joinFont, textColor: .white).boundingRect(with: CGSize(width: 200.0, height: 100.0), options: .usesLineFragmentOrigin, context: nil).size
            let joinSize = CGSize(width: ceil(joinTitleSize.width) + 36.0, height: 34.0)
            let joinRight = params.width - params.rightInset - 16.0
            let textWidth = max(10.0, joinRight - joinSize.width - 12.0 - textLeft)

            let (titleLayout, titleApply) = makeTitleLayout(TextNodeLayoutArguments(attributedString: NSAttributedString(string: item.title, font: Font.semibold(fontSize), textColor: theme.list.itemPrimaryTextColor), backgroundColor: nil, maximumNumberOfLines: 1, truncationType: .end, constrainedSize: CGSize(width: textWidth, height: .greatestFiniteMagnitude), alignment: .natural, cutout: nil, insets: UIEdgeInsets()))
            let (addressLayout, addressApply) = makeAddressLayout(TextNodeLayoutArguments(attributedString: NSAttributedString(string: item.address, font: Font.regular(floor(fontSize * 14.0 / 17.0)), textColor: theme.list.itemSecondaryTextColor), backgroundColor: nil, maximumNumberOfLines: 1, truncationType: .middle, constrainedSize: CGSize(width: textWidth, height: .greatestFiniteMagnitude), alignment: .natural, cutout: nil, insets: UIEdgeInsets()))
            let (statusText, statusColor) = owpengramPingStatus(item.ping, theme: theme)
            let dotSide: CGFloat = 8.0
            let (statusLayout, statusApply) = makeStatusLayout(TextNodeLayoutArguments(attributedString: NSAttributedString(string: statusText, font: Font.regular(floor(fontSize * 14.0 / 17.0)), textColor: statusColor), backgroundColor: nil, maximumNumberOfLines: 1, truncationType: .end, constrainedSize: CGSize(width: max(10.0, textWidth - dotSide - 6.0), height: .greatestFiniteMagnitude), alignment: .natural, cutout: nil, insets: UIEdgeInsets()))

            let verticalInset: CGFloat = 14.0
            let lineSpacing: CGFloat = 3.0
            let textHeight = titleLayout.size.height + lineSpacing + addressLayout.size.height + lineSpacing + statusLayout.size.height
            let contentSize = CGSize(width: params.width, height: max(iconSide, textHeight) + verticalInset * 2.0)
            let insets = itemListNeighborsGroupedInsets(neighbors, params)
            let layout = ListViewItemNodeLayout(contentSize: contentSize, insets: insets)
            let separatorHeight = UIScreenPixel

            return (layout, { [weak self] in
                guard let strongSelf = self else {
                    return
                }
                strongSelf.item = item

                if themeUpdated {
                    strongSelf.backgroundNode.backgroundColor = theme.list.itemBlocksBackgroundColor
                    strongSelf.topStripeNode.backgroundColor = theme.list.itemBlocksSeparatorColor
                    strongSelf.bottomStripeNode.backgroundColor = theme.list.itemBlocksSeparatorColor
                    strongSelf.highlightedBackgroundNode.backgroundColor = theme.list.itemHighlightedBackgroundColor
                    strongSelf.joinButton.setBackgroundImage(generateStretchableFilledCircleImage(diameter: joinSize.height, color: theme.list.itemCheckColors.fillColor), for: .normal)
                }
                if currentItem?.joinTitle != item.joinTitle || themeUpdated {
                    strongSelf.joinButton.setTitle(item.joinTitle, with: joinFont, with: theme.list.itemCheckColors.foregroundColor, for: .normal)
                }
                strongSelf.statusDotNode.image = generateFilledCircleImage(diameter: dotSide, color: statusColor)
                strongSelf.iconNode.image = item.icon

                let _ = titleApply()
                let _ = addressApply()
                let _ = statusApply()

                if strongSelf.backgroundNode.supernode == nil {
                    strongSelf.insertSubnode(strongSelf.backgroundNode, at: 0)
                }
                if strongSelf.topStripeNode.supernode == nil {
                    strongSelf.insertSubnode(strongSelf.topStripeNode, at: 1)
                }
                if strongSelf.bottomStripeNode.supernode == nil {
                    strongSelf.insertSubnode(strongSelf.bottomStripeNode, at: 2)
                }
                if strongSelf.maskNode.supernode == nil {
                    strongSelf.insertSubnode(strongSelf.maskNode, at: 3)
                }
                let hasCorners = itemListHasRoundedBlockLayout(params)
                var hasTopCorners = false
                var hasBottomCorners = false
                switch neighbors.top {
                case .sameSection(false):
                    strongSelf.topStripeNode.isHidden = true
                default:
                    hasTopCorners = true
                    strongSelf.topStripeNode.isHidden = hasCorners
                }
                let bottomStripeInset: CGFloat
                let bottomStripeOffset: CGFloat
                switch neighbors.bottom {
                case .sameSection(false):
                    bottomStripeInset = textLeft
                    bottomStripeOffset = -separatorHeight
                    strongSelf.bottomStripeNode.isHidden = false
                default:
                    bottomStripeInset = 0.0
                    bottomStripeOffset = 0.0
                    hasBottomCorners = true
                    strongSelf.bottomStripeNode.isHidden = hasCorners
                }
                strongSelf.maskNode.image = hasCorners ? PresentationResourcesItemList.cornersImage(theme, top: hasTopCorners, bottom: hasBottomCorners, glass: true) : nil

                let backgroundFrame = CGRect(origin: CGPoint(x: 0.0, y: -min(insets.top, separatorHeight)), size: CGSize(width: params.width, height: contentSize.height + min(insets.top, separatorHeight) + min(insets.bottom, separatorHeight)))
                strongSelf.backgroundNode.frame = backgroundFrame
                strongSelf.maskNode.frame = backgroundFrame.inset(by: UIEdgeInsets(top: 0.0, left: params.leftInset, bottom: 0.0, right: params.rightInset))
                strongSelf.topStripeNode.frame = CGRect(origin: CGPoint(x: 0.0, y: -min(insets.top, separatorHeight)), size: CGSize(width: params.width, height: separatorHeight))
                strongSelf.bottomStripeNode.frame = CGRect(origin: CGPoint(x: bottomStripeInset, y: contentSize.height + bottomStripeOffset), size: CGSize(width: params.width - params.rightInset - bottomStripeInset, height: separatorHeight))
                strongSelf.highlightedBackgroundNode.frame = CGRect(origin: CGPoint(x: 0.0, y: -UIScreenPixel), size: CGSize(width: params.width, height: contentSize.height + UIScreenPixel + UIScreenPixel))

                strongSelf.iconNode.frame = CGRect(origin: CGPoint(x: leftInset, y: floorToScreenPixels((contentSize.height - iconSide) / 2.0)), size: CGSize(width: iconSide, height: iconSide))

                var y = floorToScreenPixels((contentSize.height - textHeight) / 2.0)
                strongSelf.titleNode.frame = CGRect(origin: CGPoint(x: textLeft, y: y), size: titleLayout.size)
                y += titleLayout.size.height + lineSpacing
                strongSelf.addressNode.frame = CGRect(origin: CGPoint(x: textLeft, y: y), size: addressLayout.size)
                y += addressLayout.size.height + lineSpacing
                strongSelf.statusDotNode.frame = CGRect(origin: CGPoint(x: textLeft, y: y + floorToScreenPixels((statusLayout.size.height - dotSide) / 2.0)), size: CGSize(width: dotSide, height: dotSide))
                strongSelf.statusNode.frame = CGRect(origin: CGPoint(x: textLeft + dotSide + 6.0, y: y), size: statusLayout.size)

                strongSelf.joinButton.frame = CGRect(origin: CGPoint(x: joinRight - joinSize.width, y: floorToScreenPixels((contentSize.height - joinSize.height) / 2.0)), size: joinSize)
                strongSelf.joinButton.accessibilityLabel = "\(item.joinTitle) \(item.title)"

                strongSelf.activateArea.frame = CGRect(origin: CGPoint(x: params.leftInset, y: 0.0), size: CGSize(width: joinRight - joinSize.width - 8.0 - params.leftInset, height: contentSize.height))
                strongSelf.activateArea.accessibilityLabel = item.title
                strongSelf.activateArea.accessibilityValue = "\(item.address), \(statusText)"
                strongSelf.activateArea.accessibilityTraits = .button
            })
        }
    }

    override func setHighlighted(_ highlighted: Bool, at point: CGPoint, animated: Bool) {
        super.setHighlighted(highlighted, at: point, animated: animated)

        if highlighted && !self.joinButton.frame.contains(point) {
            self.highlightedBackgroundNode.alpha = 1.0
            if self.highlightedBackgroundNode.supernode == nil {
                self.insertSubnode(self.highlightedBackgroundNode, aboveSubnode: self.bottomStripeNode)
            }
        } else if self.highlightedBackgroundNode.supernode != nil {
            if animated {
                self.highlightedBackgroundNode.layer.animateAlpha(from: self.highlightedBackgroundNode.alpha, to: 0.0, duration: 0.4, completion: { [weak self] completed in
                    if completed {
                        self?.highlightedBackgroundNode.removeFromSupernode()
                    }
                })
                self.highlightedBackgroundNode.alpha = 0.0
            } else {
                self.highlightedBackgroundNode.removeFromSupernode()
            }
        }
    }

    override func animateInsertion(_ currentTimestamp: Double, duration: Double, options: ListViewItemAnimationOptions) {
        self.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.4)
    }

    override func animateRemoved(_ currentTimestamp: Double, duration: Double) {
        self.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.15, removeOnCompletion: false)
    }
}
