import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'friends.dart';
import 'models.dart';

/// Accounts, conversations and replies, all saved on this device.
///
/// This is the only class that knows where data lives. Messages to and from
/// real people travel through `NearbyService`, which keeps them here.
class ChatStore extends ChangeNotifier {
  ChatStore(
    this._prefs, {
    Random? random,
    this.replyDelay = const Duration(milliseconds: 1400),
  }) : _random = random ?? Random() {
    final saved = _prefs.getString('accounts');
    if (saved != null) {
      for (final json in jsonDecode(saved) as List) {
        final account = Account.fromJson(json as Map<String, dynamic>);
        _accounts[account.email] = account;
      }
    }
    final email = _prefs.getString('session');
    if (_accounts.containsKey(email)) _open(_accounts[email]!);
  }

  final SharedPreferences _prefs;
  final Random _random;
  final Duration replyDelay;

  final Map<String, Account> _accounts = {};
  final Map<String, List<Message>> _chats = {};
  final Map<String, int> _unread = {};
  final Map<String, Contact> _contacts = {};
  final Map<String, Timer> _pending = {};
  String? _visibleFriend;
  Account? _me;

  Account? get me => _me;
  List<Message> messages(String friendId) => _chats[friendId] ?? const [];
  int unread(String friendId) => _unread[friendId] ?? 0;
  bool isTyping(String friendId) => _pending.containsKey(friendId);

  Contact? contact(String id) => _contacts[id];
  List<Contact> get contacts => [..._contacts.values];

  /// Friends and accepted contacts, most recent conversation first.
  List<ChatPartner> get chatsByRecent {
    DateTime last(ChatPartner p) =>
        messages(p.id).lastOrNull?.at ??
        (p is Contact ? p.since : DateTime.fromMillisecondsSinceEpoch(0));
    return [
      ...friends,
      ...contacts.where((c) => c.status == ContactStatus.accepted),
    ]..sort((a, b) => last(b).compareTo(last(a)));
  }

  // Accounts. Each method returns an error to show, or null on success.

  String? signUp(String name, String email, String password) {
    email = _normalise(email);
    if (_accounts.containsKey(email)) {
      return 'There is already an account with that email.';
    }
    _saveAccount(_makeAccount(name.trim(), email, password));
    _open(_accounts[email]!);
    return null;
  }

  String? signIn(String email, String password) {
    final account = _accounts[_normalise(email)];
    if (account == null || account.hash != _hash(account.salt, password)) {
      return 'That email and password do not match.';
    }
    _open(account);
    return null;
  }

  /// There is no server to send a reset email, so the name is the check.
  String? resetPassword(String email, String name, String password) {
    final account = _accounts[_normalise(email)];
    if (account == null ||
        account.name.toLowerCase() != name.trim().toLowerCase()) {
      return 'No account on this device matches that email and name.';
    }
    _saveAccount(_makeAccount(account.name, account.email, password));
    return null;
  }

  void signOut() {
    _close();
    _prefs.remove('session');
    notifyListeners();
  }

  // Nearby people.

  bool get nearbyEnabled =>
      _me != null && (_prefs.getBool('nearby:${_me!.email}') ?? false);

  set nearbyEnabled(bool value) {
    if (_me == null) return;
    _prefs.setBool('nearby:${_me!.email}', value);
    notifyListeners();
  }

  /// The secret behind this account's identity, made on first use.
  List<int> identitySeed() {
    final key = 'identity:${_me!.email}';
    final saved = _prefs.getString(key);
    if (saved != null) return base64Decode(saved);
    final seed = _randomBytes(32);
    _prefs.setString(key, base64Encode(seed));
    return seed;
  }

  void putContact(Contact contact) {
    _contacts[contact.id] = contact;
    _saveChats();
    notifyListeners();
  }

  /// Forgets a contact and everything said.
  void removeContact(String id) {
    _contacts.remove(id);
    clearChat(id);
  }

  void addMessage(String chatId, Message message) {
    _chats.putIfAbsent(chatId, () => []).add(message);
    _saveChats();
    notifyListeners();
  }

  void receiveMessage(String chatId, Message message) {
    if (_visibleFriend != chatId) _unread[chatId] = unread(chatId) + 1;
    addMessage(chatId, message);
  }

  void markDelivered(String chatId, String messageId) {
    final chat = _chats[chatId];
    final i = chat?.indexWhere((m) => m.mine && m.id == messageId) ?? -1;
    if (i < 0 || chat![i].delivered) return;
    chat[i] = chat[i].asDelivered();
    _saveChats();
    notifyListeners();
  }

  // Conversations.

  void send(String friendId, String text) {
    text = text.trim();
    if (text.isEmpty || _me == null) return;
    _add(friendId, text, mine: true);
    _scheduleReply(friendId);
    _saveChats();
    notifyListeners();
  }

  void clearChat(String friendId) {
    _pending.remove(friendId)?.cancel();
    _chats.remove(friendId);
    _unread.remove(friendId);
    _saveChats();
    notifyListeners();
  }

  /// Marks a conversation as on screen, so its messages count as read.
  void openChat(String friendId) {
    _visibleFriend = friendId;
    if (_unread.remove(friendId) != null) {
      _saveChats();
      notifyListeners();
    }
  }

  void closeChat(String friendId) {
    if (_visibleFriend == friendId) _visibleFriend = null;
  }

  void _add(String friendId, String text, {required bool mine}) {
    _chats
        .putIfAbsent(friendId, () => [])
        .add(Message(text: text, mine: mine, at: DateTime.now()));
  }

  void _scheduleReply(String friendId) {
    _pending[friendId]?.cancel();
    _pending[friendId] = Timer(replyDelay, () {
      _pending.remove(friendId);
      final friend = friends.firstWhere((f) => f.id == friendId);
      receiveMessage(
        friendId,
        Message(
          text: friend.reply(messages(friendId).last.text, _random),
          mine: false,
          at: DateTime.now(),
        ),
      );
    });
  }

  // Storage.

  void _open(Account account) {
    _close();
    _me = account;
    _prefs.setString('session', account.email);

    final saved = _prefs.getString('chats:${account.email}');
    if (saved == null) {
      for (final friend in friends.reversed) {
        _add(friend.id, friend.greeting, mine: false);
        _unread[friend.id] = 1;
      }
      _saveChats();
    } else {
      final json = jsonDecode(saved) as Map<String, dynamic>;
      (json['chats'] as Map<String, dynamic>).forEach((id, list) {
        _chats[id] = [
          for (final m in list as List)
            Message.fromJson(m as Map<String, dynamic>),
        ];
      });
      _unread.addAll((json['unread'] as Map<String, dynamic>).cast());
      for (final c in json['contacts'] as List? ?? const []) {
        final contact = Contact.fromJson(c as Map<String, dynamic>);
        _contacts[contact.id] = contact;
      }
      // Anyone who was mid-reply when the app closed picks up again.
      for (final friend in friends) {
        if (messages(friend.id).lastOrNull?.mine ?? false) {
          _scheduleReply(friend.id);
        }
      }
    }
    notifyListeners();
  }

  void _close() {
    for (final timer in _pending.values) {
      timer.cancel();
    }
    _pending.clear();
    _chats.clear();
    _unread.clear();
    _contacts.clear();
    _visibleFriend = null;
    _me = null;
  }

  void _saveChats() {
    _prefs.setString(
      'chats:${_me!.email}',
      jsonEncode({
        'chats': {
          for (final e in _chats.entries)
            e.key: [for (final m in e.value) m.toJson()],
        },
        'unread': _unread,
        'contacts': [for (final c in _contacts.values) c.toJson()],
      }),
    );
  }

  void _saveAccount(Account account) {
    _accounts[account.email] = account;
    _prefs.setString(
      'accounts',
      jsonEncode([for (final a in _accounts.values) a.toJson()]),
    );
  }

  static String _normalise(String email) => email.trim().toLowerCase();

  static Account _makeAccount(String name, String email, String password) {
    final salt = base64Encode(_randomBytes(16));
    return Account(
      name: name,
      email: email,
      salt: salt,
      hash: _hash(salt, password),
    );
  }

  static List<int> _randomBytes(int length) {
    final secure = Random.secure();
    return List.generate(length, (_) => secure.nextInt(256));
  }

  static String _hash(String salt, String password) =>
      sha256.convert(utf8.encode('$salt:$password')).toString();

  @override
  void dispose() {
    _close();
    super.dispose();
  }
}

/// Makes the [ChatStore] available to every page.
class StoreScope extends InheritedNotifier<ChatStore> {
  const StoreScope({super.key, required ChatStore store, required super.child})
    : super(notifier: store);

  /// Rebuilds the caller whenever the store changes.
  static ChatStore of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StoreScope>()!.notifier!;

  /// Reads the store without listening, for callbacks and initState.
  static ChatStore read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<StoreScope>()!.notifier!;
}
