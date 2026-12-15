import 'package:image_picker/image_picker.dart';

enum MediaSource { camera, gallery }

class MediaSelectionService {
  MediaSelectionService({ImagePicker? picker})
    : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  Future<XFile?> pickImage({
    int? imageQuality,
    double? maxWidth,
    double? maxHeight,
  }) => _picker.pickImage(
    source: ImageSource.gallery,
    imageQuality: imageQuality,
    maxWidth: maxWidth,
    maxHeight: maxHeight,
  );

  Future<List<XFile>> pickImages({
    int limit = 10,
    int? imageQuality,
    double? maxWidth,
    double? maxHeight,
  }) => _picker.pickMultiImage(
    limit: limit,
    imageQuality: imageQuality,
    maxWidth: maxWidth,
    maxHeight: maxHeight,
  );

  Future<XFile?> pickVideo({Duration? maxDuration}) =>
      _picker.pickVideo(source: ImageSource.gallery, maxDuration: maxDuration);
}
