class SyncQueueItem {
  final String id;
  final String entity;
  final String entityId;
  final String operation; // insert / update / delete
  final String payload;
  final int timestamp;
  final int synced; // 0 待同步 1 已同步

  SyncQueueItem({
    required this.id,
    required this.entity,
    required this.entityId,
    required this.operation,
    required this.payload,
    required this.timestamp,
    this.synced = 0,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'entity': entity,
        'entityId': entityId,
        'operation': operation,
        'payload': payload,
        'timestamp': timestamp,
        'synced': synced,
      };

  factory SyncQueueItem.fromMap(Map<String, dynamic> m) => SyncQueueItem(
        id: m['id'] as String,
        entity: m['entity'] as String,
        entityId: m['entityId'] as String,
        operation: m['operation'] as String,
        payload: m['payload'] as String? ?? '{}',
        timestamp: (m['timestamp'] as int?) ?? 0,
        synced: (m['synced'] as int?) ?? 0,
      );
}
