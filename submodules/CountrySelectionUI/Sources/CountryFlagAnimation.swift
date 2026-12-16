import Foundation
import UIKit
import CoreText
import AsyncDisplayKit
import Display
import AnimatedStickerNode
import TelegramAnimatedStickerNode
import AppBundle

public let anonymousNumbersCountryId = "FT"
private let anonymousNumbersFlagAnimationName = "GramDiamond"

/// OwpenGram: the server's own anonymous range ("+0" + 8 digits). help.getCountriesList sends it as the
/// virtual country "XO" (not a CLDR region): it gets a static flag image and the "Anonymous Numbers" name,
/// and, unlike Fragment's FT, stays in the country picker.
public let owpengramAnonymousNumbersCountryId = "XO"
private let owpengramAnonymousNumbersFlagImageName = "Owpengram/AnonymousNumbersFlag"

public func isOwpengramAnonymousNumbersCountry(_ countryId: String) -> Bool {
    return countryId.uppercased() == owpengramAnonymousNumbersCountryId
}

/// The XO flag as an image (nil if the asset is missing).
public func owpengramAnonymousNumbersFlagImage() -> UIImage? {
    return UIImage(bundleImageName: owpengramAnonymousNumbersFlagImageName)
}

public struct CountryFlagAnimationEmbeddedItem: Hashable {
    public let name: String
    public let fontSize: CGFloat
    /// A bundled image (OwpenGram's XO flag) rather than a bundled animation.
    public let isStaticImage: Bool

    public init(name: String, fontSize: CGFloat, isStaticImage: Bool = false) {
        self.name = name
        self.fontSize = fontSize
        self.isStaticImage = isStaticImage
    }
}

private final class CountryFlagRunDelegateData {
    let ascent: CGFloat
    let descent: CGFloat
    let width: CGFloat

    init(ascent: CGFloat, descent: CGFloat, width: CGFloat) {
        self.ascent = ascent
        self.descent = descent
        self.width = width
    }
}

private func countryFlagAnimationSide(fontSize: CGFloat) -> CGFloat {
    return floorToScreenPixels(fontSize * 24.0 / 17.0)
}

// About the width of an emoji flag glyph at this font size (the image has the emoji's own padding).
private func countryFlagStaticImageSide(fontSize: CGFloat) -> CGFloat {
    return floorToScreenPixels(fontSize * 22.0 / 17.0)
}

public func countryFlagAttributedString(countryId: String, font: UIFont, textColor: UIColor) -> NSAttributedString {
    let embeddedItem: CountryFlagAnimationEmbeddedItem
    let width: CGFloat
    if countryId == anonymousNumbersCountryId {
        embeddedItem = CountryFlagAnimationEmbeddedItem(name: anonymousNumbersFlagAnimationName, fontSize: font.pointSize)
        width = countryFlagAnimationSide(fontSize: font.pointSize)
    } else if isOwpengramAnonymousNumbersCountry(countryId) {
        embeddedItem = CountryFlagAnimationEmbeddedItem(name: owpengramAnonymousNumbersFlagImageName, fontSize: font.pointSize, isStaticImage: true)
        width = countryFlagStaticImageSide(fontSize: font.pointSize)
    } else {
        return NSAttributedString(string: emojiFlagForISOCountryCode(countryId), font: font, textColor: textColor)
    }

    let string = NSMutableAttributedString(string: "\u{FFFC}", font: font, textColor: textColor)
    let range = NSRange(location: 0, length: string.length)
    string.addAttribute(NSAttributedString.Key("Attribute__EmbeddedItem"), value: AnyHashable(embeddedItem), range: range)

    let runDelegateData = CountryFlagRunDelegateData(ascent: font.ascender, descent: font.descender, width: width)
    var callbacks = CTRunDelegateCallbacks(
        version: kCTRunDelegateCurrentVersion,
        dealloc: { dataRef in
            Unmanaged<CountryFlagRunDelegateData>.fromOpaque(dataRef).release()
        },
        getAscent: { dataRef in
            return Unmanaged<CountryFlagRunDelegateData>.fromOpaque(dataRef).takeUnretainedValue().ascent
        },
        getDescent: { dataRef in
            return Unmanaged<CountryFlagRunDelegateData>.fromOpaque(dataRef).takeUnretainedValue().descent
        },
        getWidth: { dataRef in
            return Unmanaged<CountryFlagRunDelegateData>.fromOpaque(dataRef).takeUnretainedValue().width
        }
    )
    if let runDelegate = CTRunDelegateCreate(&callbacks, Unmanaged.passRetained(runDelegateData).toOpaque()) {
        string.addAttribute(NSAttributedString.Key(kCTRunDelegateAttributeName as String), value: runDelegate, range: range)
    }
    return string
}

public func countryFlagAndNameAttributedString(countryId: String, name: String, font: UIFont, textColor: UIColor) -> NSAttributedString {
    let string = NSMutableAttributedString(attributedString: countryFlagAttributedString(countryId: countryId, font: font, textColor: textColor))
    string.append(NSAttributedString(string: " \(name)", font: font, textColor: textColor))
    return string
}

public final class CountryFlagTextAnimations {
    private var animationNodes: [DefaultAnimatedStickerNodeImpl] = []
    private var imageViews: [UIImageView] = []

    public init() {
    }

    public func update(layout: TextNodeLayout?, in containerView: UIView) {
        var frames: [(String, CGRect)] = []
        var imageFrames: [(String, CGRect)] = []
        if let layout {
            for item in layout.embeddedItems {
                guard let flagItem = item.value.base as? CountryFlagAnimationEmbeddedItem else {
                    continue
                }
                let side = flagItem.isStaticImage ? countryFlagStaticImageSide(fontSize: flagItem.fontSize) : countryFlagAnimationSide(fontSize: flagItem.fontSize)
                let center = item.rect.offsetBy(dx: layout.insets.left, dy: layout.insets.top - flagItem.fontSize * 0.04).center
                let frame = CGRect(x: floorToScreenPixels(center.x - side / 2.0), y: floorToScreenPixels(center.y - side / 2.0), width: side, height: side)
                if flagItem.isStaticImage {
                    imageFrames.append((flagItem.name, frame))
                } else {
                    frames.append((flagItem.name, frame))
                }
            }
        }

        while self.imageViews.count > imageFrames.count {
            self.imageViews.removeLast().removeFromSuperview()
        }
        for i in 0 ..< imageFrames.count {
            let (name, frame) = imageFrames[i]
            let imageView: UIImageView
            if i < self.imageViews.count {
                imageView = self.imageViews[i]
            } else {
                imageView = UIImageView()
                imageView.isUserInteractionEnabled = false
                imageView.contentMode = .scaleAspectFit
                self.imageViews.append(imageView)
            }
            imageView.image = UIImage(bundleImageName: name)
            if imageView.superview !== containerView {
                containerView.addSubview(imageView)
            }
            imageView.frame = frame
        }

        while self.animationNodes.count > frames.count {
            self.animationNodes.removeLast().view.removeFromSuperview()
        }
        for i in 0 ..< frames.count {
            let (name, frame) = frames[i]
            let animationNode: DefaultAnimatedStickerNodeImpl
            if i < self.animationNodes.count {
                animationNode = self.animationNodes[i]
            } else {
                animationNode = DefaultAnimatedStickerNodeImpl()
                animationNode.isUserInteractionEnabled = false
                let pixelSide = Int(frame.width * UIScreenScale)
                animationNode.setup(source: AnimatedStickerNodeLocalFileSource(name: name), width: pixelSide, height: pixelSide, playbackMode: .once, mode: .direct(cachePathPrefix: nil))
                self.animationNodes.append(animationNode)
            }
            if animationNode.view.superview !== containerView {
                containerView.addSubview(animationNode.view)
            }
            animationNode.frame = frame
            animationNode.updateLayout(size: frame.size)
            animationNode.visibility = true
        }
    }
}

open class CountryButtonNode: ASButtonNode {
    private let flagAnimations = CountryFlagTextAnimations()
    private let flagContainerView: UIView = {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }()

    public func setCountryTitle(countryId: String, name: String, font: UIFont, color: UIColor) {
        self.setAttributedTitle(countryFlagAndNameAttributedString(countryId: countryId, name: name, font: font, textColor: color), for: [])
        // The title begins with the flag's placeholder; VoiceOver reads the country's name.
        self.accessibilityLabel = name
        self.accessibilityTraits = .button
    }

    override open func layout() {
        super.layout()

        if self.flagContainerView.superview == nil {
            self.view.addSubview(self.flagContainerView)
        } else {
            self.view.bringSubviewToFront(self.flagContainerView)
        }
        self.flagContainerView.frame = self.titleNode.frame
        self.flagAnimations.update(layout: self.titleNode.cachedLayout, in: self.flagContainerView)
    }
}
