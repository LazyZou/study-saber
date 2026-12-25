import 'package:saber/study/data/study_data_layer.dart';
import 'package:saber/study/data/study_storage_resolver.dart';
import 'package:study_core/study_core.dart';

/// Lazily-opened bridge used by Saber's FileManager hooks and the editor.
///
/// The regular study UI keeps using its injected [StudyDataLayer]; this
/// singleton only provides lightweight link persistence for code paths that
/// do not already have a study data layer available.
class StudyNoteLinkService {
  StudyNoteLinkService._();

  /// Test seam; production code always uses the lazy default instance.
  static StudyNoteLinkService? testInstance;

  static final StudyNoteLinkService _defaultInstance = StudyNoteLinkService._();

  static StudyNoteLinkService get instance => testInstance ?? _defaultInstance;

  StudyNoteLinkService.withRepository(this._injectedRepository);

  StudyRepository? _injectedRepository;

  Future<StudyRepository>? _repositoryFuture;

  Future<StudyRepository> _repository() {
    final injected = _injectedRepository;
    if (injected != null) return Future.value(injected);
    return _repositoryFuture ??= _openRepository();
  }

  /// Shared lazy repository for code paths such as the note editor that only
  /// need to read the study library.
  Future<StudyRepository> get repository => _repository();

  Future<StudyRepository> _openRepository() async {
    final storage = await StudyStorageResolver().resolve();
    final database = await StudyDatabase.open(
      StudyStoragePaths(storage.rootDirectory),
      databaseFactory: StudyDataLayer.defaultFactory(),
    );
    return StudyRepository(database);
  }

  Future<void> addNoteLinks(
    String notePath,
    Iterable<StudyNoteReference> items,
  ) async {
    await (await _repository()).addNoteLinks(notePath, items);
  }

  Future<List<StudyNoteLink>> getNoteLinks(String notePath) async {
    return (await _repository()).getNoteLinks(notePath);
  }

  Future<void> renameNotePath(String oldPath, String newPath) async {
    await (await _repository()).renameNotePath(oldPath, newPath);
  }

  Future<void> renameNotePathPrefix(String oldPrefix, String newPrefix) async {
    await (await _repository()).renameNotePathPrefix(oldPrefix, newPrefix);
  }

  Future<void> deleteNoteLinks(String notePath) async {
    await (await _repository()).deleteNoteLinks(notePath);
  }

  Future<void> deleteNoteLinksPrefix(String prefix) async {
    await (await _repository()).deleteNoteLinksPrefix(prefix);
  }
}
