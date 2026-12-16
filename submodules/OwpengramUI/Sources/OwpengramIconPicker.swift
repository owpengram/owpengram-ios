import Foundation
import UIKit

// OwpenGram: picks a server icon from the photo library, with the system's square crop (Android
// `AddServerFragment.pickIcon`). The picker runs out of process, so it needs no photo library permission.
final class OwpengramIconPicker: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    let controller: UIImagePickerController
    private let completion: (UIImage?) -> Void
    private var finished = false
    // Keeps the picker alive while it is on screen; cleared when it closes.
    private var retainedSelf: OwpengramIconPicker?

    init(completion: @escaping (UIImage?) -> Void) {
        self.controller = UIImagePickerController()
        self.completion = completion
        super.init()
        self.controller.sourceType = .photoLibrary
        self.controller.mediaTypes = ["public.image"]
        self.controller.allowsEditing = true
        self.controller.delegate = self
        self.retainedSelf = self
    }

    private func finish(_ image: UIImage?) {
        if self.finished {
            return
        }
        self.finished = true
        self.retainedSelf = nil
        let completion = self.completion
        self.controller.dismiss(animated: true, completion: {
            completion(image)
        })
    }

    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        let image = (info[.editedImage] as? UIImage) ?? (info[.originalImage] as? UIImage)
        self.finish(image)
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        self.finish(nil)
    }
}
