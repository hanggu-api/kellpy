import '../../services/store_service.dart';

class ConversationMessage {
  const ConversationMessage({
    required this.id,
    required this.body,
    required this.createdAt,
    required this.mine,
    this.senderName,
  });

  final String id;
  final String body;
  final DateTime? createdAt;
  final bool mine;
  final String? senderName;
}

class ConversationSnapshot {
  const ConversationSnapshot({required this.canSend, required this.messages});

  final bool canSend;
  final List<ConversationMessage> messages;
}

abstract interface class ConversationDataSource {
  Future<ConversationSnapshot> load();
  Future<ConversationMessage> sendText(String body);
}

class StoreOrderConversationDataSource implements ConversationDataSource {
  StoreOrderConversationDataSource({
    required this.service,
    required this.orderId,
    required this.channel,
  });

  final StoreService service;
  final String orderId;
  final String channel;

  @override
  Future<ConversationSnapshot> load() async {
    final conversation = await service.getStoreOrderChatMessages(
      orderId: orderId,
      channel: channel,
    );
    return ConversationSnapshot(
      canSend: conversation.canSend,
      messages: conversation.messages
          .map(
            (message) => ConversationMessage(
              id: message.id,
              body: message.body,
              createdAt: message.createdAt,
              mine: message.mine,
              senderName: message.senderName,
            ),
          )
          .toList(growable: false),
    );
  }

  @override
  Future<ConversationMessage> sendText(String body) async {
    final message = await service.sendStoreOrderChatMessage(
      orderId: orderId,
      channel: channel,
      body: body,
    );
    return ConversationMessage(
      id: message.id,
      body: message.body,
      createdAt: message.createdAt,
      mine: message.mine,
      senderName: message.senderName,
    );
  }
}
