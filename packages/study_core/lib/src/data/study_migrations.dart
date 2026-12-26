import 'package:sqflite_common/sqlite_api.dart';

/// Versioned SQLite schema. A new version must append a step here and raise
/// [StudyDatabase.currentVersion] in the same change.
abstract final class StudyMigrations {
  static Future<void> migrate(
    Database db, {
    required int from,
    required int to,
  }) async {
    if (from > to) {
      throw StateError('Database downgrade is not supported: $from -> $to');
    }
    var version = from;
    if (version < 1 && to >= 1) {
      await _createVersion1(db);
      version = 1;
    }
    if (version < 2 && to >= 2) {
      await _createVersion2(db);
      version = 2;
    }
    if (version < 3 && to >= 3) {
      await _createVersion3(db);
      version = 3;
    }
    if (version != to) {
      throw StateError(
        'No migration registered from schema version $version to $to.',
      );
    }
  }

  static Future<void> _createVersion1(Database db) async {
    final batch = db.batch();
    batch.execute('''
CREATE TABLE study_schema_migrations (
  version INTEGER PRIMARY KEY,
  applied_at TEXT NOT NULL
)
''');
    batch.execute('''
CREATE TABLE knowledge_points (
  id TEXT PRIMARY KEY,
  grade TEXT NOT NULL,
  subject TEXT NOT NULL,
  textbook_version TEXT,
  volume TEXT,
  chapter_path_json TEXT NOT NULL,
  title TEXT NOT NULL,
  summary TEXT,
  content TEXT NOT NULL,
  keywords_json TEXT NOT NULL,
  difficulty INTEGER CHECK(difficulty IS NULL OR difficulty BETWEEN 1 AND 5),
  prerequisite_ids_json TEXT NOT NULL,
  related_ids_json TEXT NOT NULL,
  asset_ids_json TEXT NOT NULL,
  source TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
)
''');
    batch.execute(
      'CREATE INDEX idx_study_kp_grade_subject '
      'ON knowledge_points(grade, subject)',
    );
    batch.execute('''
CREATE TABLE question_papers (
  id TEXT PRIMARY KEY,
  title TEXT NOT NULL,
  grade TEXT NOT NULL,
  subject TEXT NOT NULL,
  term TEXT,
  year INTEGER,
  exam_type TEXT,
  total_score REAL,
  duration_minutes INTEGER,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
)
''');
    batch.execute(
      'CREATE INDEX idx_study_papers_grade_subject '
      'ON question_papers(grade, subject)',
    );
    batch.execute('''
CREATE TABLE questions (
  id TEXT PRIMARY KEY,
  paper_id TEXT NOT NULL REFERENCES question_papers(id) ON DELETE RESTRICT,
  type TEXT NOT NULL,
  section TEXT,
  question_order INTEGER,
  stem TEXT NOT NULL,
  options_json TEXT NOT NULL,
  answer TEXT,
  explanation TEXT,
  knowledge_point_ids_json TEXT NOT NULL,
  difficulty INTEGER CHECK(difficulty IS NULL OR difficulty BETWEEN 1 AND 5),
  score REAL,
  asset_ids_json TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
)
''');
    batch.execute(
      'CREATE INDEX idx_study_questions_paper ON questions(paper_id)',
    );
    batch.execute('CREATE INDEX idx_study_questions_type ON questions(type)');
    batch.execute('''
CREATE TABLE question_kp_links (
  question_id TEXT NOT NULL REFERENCES questions(id) ON DELETE CASCADE,
  knowledge_point_id TEXT NOT NULL,
  source TEXT NOT NULL CHECK(source IN ('imported', 'manual', 'ai')),
  status TEXT NOT NULL CHECK(status IN ('suggested', 'confirmed', 'ignored')),
  reason TEXT,
  confidence REAL CHECK(confidence IS NULL OR (confidence >= 0 AND confidence <= 1)),
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  PRIMARY KEY (question_id, knowledge_point_id),
  CHECK(
    (source = 'imported' AND status = 'confirmed') OR
    (source = 'manual' AND status = 'confirmed') OR
    source = 'ai'
  )
)
''');
    batch.execute(
      'CREATE INDEX idx_study_links_kp ON question_kp_links(knowledge_point_id)',
    );
    batch.execute('''
CREATE TABLE study_assets (
  id TEXT PRIMARY KEY,
  sha256 TEXT NOT NULL,
  mime TEXT NOT NULL,
  byte_size INTEGER NOT NULL,
  local_path TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
)
''');
    batch.execute(
      'CREATE INDEX idx_study_assets_sha256 ON study_assets(sha256)',
    );
    batch.execute('''
CREATE TABLE ai_generations (
  id TEXT PRIMARY KEY,
  question_id TEXT NOT NULL REFERENCES questions(id) ON DELETE CASCADE,
  model TEXT NOT NULL,
  prompt_version TEXT NOT NULL,
  generated_at TEXT NOT NULL,
  raw_response TEXT NOT NULL,
  answer TEXT NOT NULL,
  explanation_markdown TEXT NOT NULL,
  suggested_links_json TEXT NOT NULL,
  insufficient_basis INTEGER NOT NULL CHECK(insufficient_basis IN (0, 1)),
  adopted INTEGER NOT NULL CHECK(adopted IN (0, 1)),
  created_at TEXT NOT NULL
)
''');
    batch.execute(
      'CREATE INDEX idx_study_ai_question ON ai_generations(question_id)',
    );
    batch.execute(
      'CREATE UNIQUE INDEX idx_study_ai_one_adopted '
      'ON ai_generations(question_id) WHERE adopted = 1',
    );
    batch.insert('study_schema_migrations', {
      'version': 1,
      'applied_at': DateTime.now().toUtc().toIso8601String(),
    });
    await batch.commit(noResult: true);
  }

  /// Adds note <-> knowledge point / question associations.
  ///
  /// There is intentionally no foreign key to `knowledge_points` or
  /// `questions`: a note may keep a reference to an item that is not present
  /// (for example, a deleted or not-yet-imported item), and the UI shows it as
  /// a missing target.
  static Future<void> _createVersion2(Database db) async {
    final batch = db.batch();
    batch.execute('''
CREATE TABLE study_note_links (
  note_path TEXT NOT NULL,
  item_type TEXT NOT NULL CHECK(item_type IN ('knowledge_point', 'question')),
  item_id TEXT NOT NULL,
  created_at TEXT NOT NULL,
  PRIMARY KEY (note_path, item_type, item_id)
)
''');
    batch.execute(
      'CREATE INDEX idx_study_note_links_item '
      'ON study_note_links(item_type, item_id)',
    );
    batch.insert('study_schema_migrations', {
      'version': 2,
      'applied_at': DateTime.now().toUtc().toIso8601String(),
    });
    await batch.commit(noResult: true);
  }

  /// Adds the local-only "key" marks for knowledge points.
  ///
  /// There is intentionally no foreign key to `knowledge_points`: a mark may
  /// refer to an item that is not present (for example, it was marked before
  /// an import or the item was removed outside the repository). Deleting a
  /// knowledge point cleans up its mark explicitly in the repository.
  ///
  /// The table is never read or written by the JSON import/export service, so
  /// key marks stay local and are not part of an exported document.
  static Future<void> _createVersion3(Database db) async {
    final batch = db.batch();
    batch.execute('''
CREATE TABLE study_key_knowledge_points (
  knowledge_point_id TEXT PRIMARY KEY,
  created_at TEXT NOT NULL
)
''');
    batch.execute(
      'CREATE INDEX idx_study_key_kps_created '
      'ON study_key_knowledge_points(created_at)',
    );
    batch.insert('study_schema_migrations', {
      'version': 3,
      'applied_at': DateTime.now().toUtc().toIso8601String(),
    });
    await batch.commit(noResult: true);
  }
}
