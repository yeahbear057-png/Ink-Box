# 墨匣 · 云同步服务协议

同步为可选功能。客户端本地优先，所有写操作会先写入 `sync_queue` 表。未配置端点时不发起任何网络请求。

## 鉴权

当前协议使用 `userId` 作为数据隔离标识（由客户端登录用户 ID 提供）。生产环境应在网关层替换为正式鉴权（如腾讯云 API 网关 IAM、JWT），不要直接信任客户端传入的 userId。

## 推送变更

```
POST {endpoint}/push
Content-Type: application/json
```

请求体：

```json
{
  "userId": "user_id_here",
  "items": [
    {
      "id": "uuid",
      "entity": "books",
      "entityId": "book_uuid",
      "operation": "update",
      "payload": "{\"id\":\"book_uuid\",\"title\":\"书名\", ...}",
      "timestamp": 1730000000000
    }
  ]
}
```

- `entity` 取值：`books` / `chapters` / `outline_nodes` / `settings`
- `operation` 取值：`update` / `delete`
- `payload` 为 JSON 字符串，内容是该实体的完整字段（删除操作含 `id` 与 `deleted`）
- `timestamp` 为客户端毫秒时间戳

响应：`200 OK`，body 可为空。

## 拉取变更

```
GET {endpoint}/pull?userId=user_id_here
```

响应：

```json
{
  "items": [
    {
      "entity": "books",
      "payload": { "id": "book_uuid", "title": "书名", "updatedAt": 1730000000000 },
      "timestamp": 1730000000000
    }
  ]
}
```

- `payload` 此处为 JSON 对象（非字符串）
- 客户端按 `timestamp` 与本地记录比较，执行 last-write-wins 合并

## 服务端最小实现要点

1. 按 `userId` + `entity` + `entityId` 存储最新记录。
2. `/pull` 返回上次同步时间点之后的变更（可在请求中增加 `since` 参数扩展）。
3. 同一实体多条变更只保留时间戳最大的一条。
4. 建议用腾讯云函数 SCF + API 网关 + 云数据库实现，按 userId 建立访问权限隔离。

## 客户端行为

- 「立即同步」按钮：先推送本地队列，成功后标记为已同步；再拉取远端变更并合并。
- 网络或服务端异常时返回错误信息，本地数据不受影响，队列保留待下次重试。
