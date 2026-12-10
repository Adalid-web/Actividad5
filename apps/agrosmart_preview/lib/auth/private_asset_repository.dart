part of 'local_auth.dart';

class PrivateAssetSummary {
  final String id, format, digest, createdAt;
  final String? cropId;
  final int size;
  const PrivateAssetSummary(
    this.id,
    this.format,
    this.digest,
    this.createdAt,
    this.cropId,
    this.size,
  );
  factory PrivateAssetSummary._row(QueryRow row) => PrivateAssetSummary(
    row.read<String>('id'),
    row.read<String>('format'),
    row.read<String>('digest'),
    row.read<String>('created_at'),
    row.readNullable<String>('crop_id'),
    row.read<int>('byte_count'),
  );
}

class PlantPhotoOrigin {
  final String kind;
  final String? sourceSha;
  final int? page, index;
  const PlantPhotoOrigin(this.kind, {this.sourceSha, this.page, this.index});
  void validate() {
    if (!const {
          'camera_gallery',
          'local_file',
          'pdf_image',
          'unspecified',
        }.contains(kind) ||
        sourceSha != null && !RegExp(r'^[a-f0-9]{64}$').hasMatch(sourceSha!)) {
      throw const AuthDenied();
    }
    if (kind == 'pdf_image') {
      if (sourceSha == null ||
          page == null ||
          page! < 1 ||
          page! > 50 ||
          index == null ||
          index! < 1 ||
          index! > 100) {
        throw const AuthDenied();
      }
    } else if (page != null || index != null) {
      throw const AuthDenied();
    }
  }
}

class PlantProvenance {
  final String origin, engine, preprocess, plotId;
  final String? sourceSha, assetId, abstention;
  final int? page, index;
  const PlantProvenance(
    this.origin,
    this.engine,
    this.preprocess,
    this.plotId,
    this.sourceSha,
    this.assetId,
    this.abstention,
    this.page,
    this.index,
  );
}

extension PrivateAiAssets on LocalAuth {
  static const _formats = {
    'jpeg',
    'png',
    'webp',
    'bmp',
    'tiff',
    'gif',
    'svg',
    'heif',
    'pdf',
    'docx',
    'txt',
    'csv',
    'xlsx',
    'json',
  };
  Future<void> _assetPermit(
    LocalSession session,
    String org,
    String? crop, {
    bool write = false,
  }) async {
    if (!modelRegistryEnabled) throw const AuthDenied();
    await _insightMember(session, org);
    if (crop != null) {
      if (!LocalAuth._resourceId(crop)) throw const AuthDenied();
      await _farmActor(
        session,
        org,
        write ? 'activity.create' : 'activity.read',
        'activity.read',
        kind: 'cropBatch',
        resource: crop,
      );
    }
    _check(session);
  }

  Future<QueryRow> _assetRow(
    LocalSession session,
    String org,
    String id,
  ) async {
    if (!LocalAuth._resourceId(id)) throw const AuthDenied();
    await _assetPermit(session, org, null);
    final rows = await _select(
      'SELECT * FROM private_ai_assets WHERE organization_id=? AND user_id=? AND id=?',
      [org, session.userId, id],
    );
    if (rows.length != 1) throw const AuthDenied();
    final row = rows.single;
    await _assetPermit(session, org, row.readNullable<String>('crop_id'));
    return row;
  }

  Future<Uint8List> _assetPlain(
    LocalSession session,
    String org,
    QueryRow row,
  ) async {
    final meta = PrivateAssetSummary._row(row);
    if (row.read<int>('key_version') != 1) throw const AuthDenied();
    final box = SecretBox(
      row.read<Uint8List>('ciphertext'),
      nonce: row.read<Uint8List>('nonce'),
      mac: Mac(row.read<Uint8List>('tag')),
    );
    return _db.privateAssetCipher.open(
      box,
      PrivateAssetCipher.aad(
        org,
        session.userId,
        meta.id,
        meta.cropId,
        meta.format,
        meta.digest,
        meta.size,
        meta.createdAt,
      ),
      meta.digest,
      meta.size,
    );
  }

  // Caller already holds _exclusive and a DB transaction. Deduplication is
  // within owner, organization AND resource; even duplicates must authenticate.
  Future<PrivateAssetSummary> _storeAsset(
    LocalSession session,
    String org,
    String? crop,
    String format,
    Uint8List bytes, {
    required bool Function() active,
  }) async {
    await _assetPermit(session, org, crop, write: true);
    if (!active() ||
        !_formats.contains(format) ||
        bytes.isEmpty ||
        bytes.length > PrivateAssetCipher.maxBytes) {
      throw const AuthDenied();
    }
    final digest = await PrivateAssetCipher.digest(bytes);
    final same = await _select(
      "SELECT * FROM private_ai_assets WHERE organization_id=? AND user_id=? AND coalesce(crop_id,'')=? AND digest=? AND format=?",
      [org, session.userId, crop ?? '', digest, format],
    );
    if (same.isNotEmpty) {
      final plain = await _assetPlain(session, org, same.single);
      try {
        if (!active()) throw const AuthDenied();
        await _assetPermit(session, org, crop, write: true);
        if (!active()) throw const AuthDenied();
        return PrivateAssetSummary._row(same.single);
      } finally {
        plain.fillRange(0, plain.length, 0);
      }
    }
    final pages =
        (await _db.customSelect('PRAGMA page_count').getSingle())
                .data
                .values
                .single
            as int;
    final pageSize =
        (await _db.customSelect('PRAGMA page_size').getSingle())
                .data
                .values
                .single
            as int;
    if (pages * pageSize + bytes.length > 48 * 1024 * 1024) {
      throw const FarmConflict();
    }
    final id = newId(), now = LocalAgriculturalServices._utc(DateTime.now());
    final box = await _db.privateAssetCipher.seal(
      bytes,
      PrivateAssetCipher.aad(
        org,
        session.userId,
        id,
        crop,
        format,
        digest,
        bytes.length,
        now,
      ),
    );
    if (!active()) throw const AuthDenied();
    await _assetPermit(session, org, crop, write: true);
    await _db.customStatement(
      'INSERT INTO private_ai_assets(organization_id,user_id,id,crop_id,format,digest,byte_count,created_at,nonce,ciphertext,tag,key_version) VALUES(?,?,?,?,?,?,?,?,?,?,?,1)',
      [
        org,
        session.userId,
        id,
        crop,
        format,
        digest,
        bytes.length,
        now,
        Uint8List.fromList(box.nonce),
        Uint8List.fromList(box.cipherText),
        Uint8List.fromList(box.mac.bytes),
      ],
    );
    await _farmChanged(session);
    final actor = (await _select(
      "SELECT id FROM organization_members WHERE organization_id=? AND user_id=? AND status='active'",
      [org, session.userId],
    )).single.read<String>('id');
    await _db.customStatement(farmAudit, [
      newId(),
      org,
      actor,
      'local.ai.asset_retained',
      id,
      now,
    ]);
    _check(session);
    if (!active()) throw const AuthDenied();
    return PrivateAssetSummary(id, format, digest, now, crop, bytes.length);
  }

  Future<PrivateAssetSummary> retainVerifiedAttachment(
    String org,
    String path,
    String digest, {
    required LocalSession expected,
    required bool consent,
    required LocalComputeWorker worker,
    required bool Function() active,
  }) => _exclusive(() async {
    final session = _require();
    if (!identical(expected, session) ||
        !consent ||
        !active() ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest)) {
      throw const AuthDenied();
    }
    await _db.transaction(() => _assetPermit(session, org, null));
    final verified = await worker.verifiedAttachment(
      path,
      digest,
      current: () => active() && identical(this.session, session),
    );
    try {
      return await _db.transaction(
        () => _storeAsset(
          session,
          org,
          null,
          verified.$1,
          verified.$2,
          active: active,
        ),
      );
    } finally {
      verified.$2.fillRange(0, verified.$2.length, 0);
    }
  });
  Future<List<PrivateAssetSummary>> privateAssets(
    String org, {
    required LocalSession expected,
  }) => _exclusive(() async {
    final session = _require();
    if (!identical(expected, session)) throw const AuthDenied();
    return _db.transaction(() async {
      await _assetPermit(session, org, null);
      final rows = await _select(
        'SELECT id,format,digest,created_at,crop_id,byte_count FROM private_ai_assets WHERE organization_id=? AND user_id=? ORDER BY created_at DESC,id',
        [org, session.userId],
      );
      final result = <PrivateAssetSummary>[];
      for (final row in rows) {
        try {
          await _assetPermit(session, org, row.readNullable<String>('crop_id'));
          result.add(PrivateAssetSummary._row(row));
        } on AuthDenied {
          _check(session);
        }
      }
      _check(session);
      return List<PrivateAssetSummary>.unmodifiable(result);
    });
  });
  Future<Uint8List> readPrivatePlantPhoto(
    String org,
    String id, {
    required LocalSession expected,
    required bool Function() active,
  }) => _exclusive(() async {
    final session = _require();
    if (!identical(expected, session) || !active()) throw const AuthDenied();
    return _db.transaction(() async {
      final row = await _assetRow(session, org, id);
      if (row.readNullable<String>('crop_id') == null ||
          row.read<String>('format') != 'jpeg') {
        throw const AuthDenied();
      }
      final bytes = await _assetPlain(session, org, row);
      try {
        await _assetPermit(session, org, row.read<String>('crop_id'));
        if (!active()) throw const AuthDenied();
        return bytes;
      } catch (_) {
        bytes.fillRange(0, bytes.length, 0);
        rethrow;
      }
    });
  });
  Future<Map<String, Object?>> previewPrivateAsset(
    String org,
    String id, {
    required LocalSession expected,
    required LocalComputeWorker worker,
    required bool Function() active,
  }) => _exclusive(() async {
    final session = _require();
    if (!identical(expected, session) || !active()) throw const AuthDenied();
    final bytesAndFormat = await _db.transaction(() async {
      final row = await _assetRow(session, org, id);
      if (row.readNullable<String>('crop_id') != null) throw const AuthDenied();
      final plain = await _assetPlain(session, org, row);
      try {
        await _assetPermit(session, org, row.readNullable<String>('crop_id'));
        if (!active()) throw const AuthDenied();
        return (plain, row.read<String>('format'), row.read<String>('digest'));
      } catch (_) {
        plain.fillRange(0, plain.length, 0);
        rethrow;
      }
    });
    try {
      final result = await worker.previewVerifiedBytes(
        bytesAndFormat.$1,
        bytesAndFormat.$2,
        current: () => active() && identical(this.session, session),
      );
      await _db.transaction(() => _assetRow(session, org, id));
      _check(session);
      if (!active() ||
          result['sha256'] != bytesAndFormat.$3 ||
          result['format'] != bytesAndFormat.$2 ||
          result['size'] != bytesAndFormat.$1.length) {
        throw const AuthDenied();
      }
      return result;
    } finally {
      bytesAndFormat.$1.fillRange(0, bytesAndFormat.$1.length, 0);
    }
  });
  Future<Map<String, Object?>> selectPrivatePdf(
    String org,
    String id,
    int page,
    int index, {
    required LocalSession expected,
    required LocalComputeWorker worker,
    required bool Function() active,
  }) => _exclusive(() async {
    final session = _require();
    if (!identical(expected, session) || !active()) throw const AuthDenied();
    final item = await _db.transaction(() async {
      final row = await _assetRow(session, org, id);
      if (row.read<String>('format') != 'pdf') throw const AuthDenied();
      return (await _assetPlain(session, org, row), row.read<String>('digest'));
    });
    try {
      final result = await worker.selectVerifiedPdf(
        item.$1,
        page,
        index,
        item.$2,
        current: () => active() && identical(this.session, session),
      );
      await _db.transaction(() => _assetRow(session, org, id));
      _check(session);
      if (!active()) throw const AuthDenied();
      return result;
    } finally {
      item.$1.fillRange(0, item.$1.length, 0);
    }
  });
  Future<void> deletePrivateAsset(
    String org,
    String id, {
    required LocalSession expected,
    required bool consent,
  }) => _exclusive(() async {
    final session = _require();
    if (!identical(expected, session) || !consent) throw const AuthDenied();
    await _db.transaction(() async {
      final row = await _assetRow(session, org, id);
      await _assetPermit(
        session,
        org,
        row.readNullable<String>('crop_id'),
        write: true,
      );
      // FK RESTRICT blocks deletion while a retained diagnosis references it.
      await _db.customStatement(
        'DELETE FROM private_ai_assets WHERE organization_id=? AND user_id=? AND id=?',
        [org, session.userId, id],
      );
      await _farmChanged(session);
      final actor = (await _select(
        "SELECT id FROM organization_members WHERE organization_id=? AND user_id=? AND status='active'",
        [org, session.userId],
      )).single.read<String>('id');
      await _db.customStatement(farmAudit, [
        newId(),
        org,
        actor,
        'local.ai.asset_removed',
        id,
        _now(),
      ]);
      _check(session);
    });
  });
  Future<void> _retainPlantProvenance(
    LocalSession session,
    String org,
    String crop,
    String analysis,
    String? asset,
    PlantPhotoOrigin source,
    String engine,
    String? abstention,
  ) async {
    if (!modelRegistryEnabled) return;
    source.validate();
    await _assetPermit(session, org, crop, write: true);
    final row = (await _select(
      'SELECT plot_id FROM crop_batches WHERE organization_id=? AND id=?',
      [org, crop],
    )).single;
    // Remote service contract does not disclose preprocessing. Never guess.
    final prep = engine == 'remote_qa'
        ? 'unreported'
        : 'rgb128_bilinear_integer_v2';
    await _db.customStatement(
      'INSERT INTO private_plant_provenance VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [
        org,
        session.userId,
        analysis,
        asset,
        crop,
        row.read<String>('plot_id'),
        source.kind,
        source.sourceSha,
        source.page,
        source.index,
        prep,
        engine,
        abstention,
      ],
    );
    await _farmChanged(session);
  }

  Future<PlantProvenance?> plantProvenance(
    String org,
    String analysis,
  ) => _exclusive(() async {
    final session = _require();
    if (!modelRegistryEnabled || !LocalAuth._resourceId(analysis)) {
      throw const AuthDenied();
    }
    return _db.transaction(() async {
      await _assetPermit(session, org, null);
      final rows = await _select(
        'SELECT * FROM private_plant_provenance WHERE organization_id=? AND user_id=? AND analysis_id=?',
        [org, session.userId, analysis],
      );
      if (rows.isEmpty) return null;
      final row = rows.single;
      await _assetPermit(session, org, row.read<String>('crop_id'));
      return PlantProvenance(
        row.read<String>('origin'),
        row.read<String>('engine'),
        row.read<String>('preprocess'),
        row.read<String>('plot_id'),
        row.readNullable<String>('source_sha'),
        row.readNullable<String>('asset_id'),
        row.readNullable<String>('abstention'),
        row.readNullable<int>('page'),
        row.readNullable<int>('image_index'),
      );
    });
  });
}
