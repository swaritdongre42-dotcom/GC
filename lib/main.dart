
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const String _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const String _supabasePublishableKey =
    String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

class GCBackendConfig {
  static const String url = _supabaseUrl;
  static const String publishableKey = _supabasePublishableKey;

  static bool get isConfigured =>
      url.startsWith('https://') &&
      url.endsWith('.supabase.co') &&
      publishableKey.isNotEmpty;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Supabase is initialized only when valid project values are supplied
  // through --dart-define. The app can still open in preview mode otherwise.
  if (GCBackendConfig.isConfigured) {
    await Supabase.initialize(
      url: GCBackendConfig.url,
      publishableKey: GCBackendConfig.publishableKey,
    );
  }

  runApp(const GCApp());
}

class GCApp extends StatelessWidget {
  const GCApp({super.key});

  static const Color background = Color(0xFF090912);
  static const Color surface = Color(0xFF171625);
  static const Color primary = Color(0xFF8B5CF6);
  static const Color lilac = Color(0xFFD8B4FE);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GC',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: background,
        colorScheme: const ColorScheme.dark(
          primary: primary,
          secondary: lilac,
          surface: surface,
        ),
        useMaterial3: true,
      ),
      home: const AuthFlowPage(),
    );
  }
}


class AuthFlowPage extends StatefulWidget {
  const AuthFlowPage({super.key});

  @override
  State<AuthFlowPage> createState() => _AuthFlowPageState();
}

class _AuthFlowPageState extends State<AuthFlowPage> {
  int step = 0;
  String selectedEmail = '';
  final TextEditingController passwordController = TextEditingController();
  final TextEditingController confirmPasswordController = TextEditingController();
  final TextEditingController nameController = TextEditingController();
  final TextEditingController usernameController = TextEditingController();

  @override
  void dispose() {
    passwordController.dispose();
    confirmPasswordController.dispose();
    nameController.dispose();
    usernameController.dispose();
    super.dispose();
  }

  Future<void> chooseGoogleAccount() async {
    final email = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: GCApp.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Center(
                child: Icon(Icons.horizontal_rule_rounded, color: Colors.white30, size: 38),
              ),
              const SizedBox(height: 10),
              const Text(
                'Choose an account',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              const Text(
                'This is a preview of the Google account step. Real Google sign-in will be connected with the backend.',
                style: TextStyle(color: Colors.white60, height: 1.45),
              ),
              const SizedBox(height: 20),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFF6741A5),
                  child: Text('D', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                ),
                title: const Text('Demo account'),
                subtitle: const Text('demo.user@example.com'),
                trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 15, color: GCApp.lilac),
                onTap: () => Navigator.pop(sheetContext, 'demo.user@example.com'),
              ),
              const Divider(color: Colors.white12, height: 24),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () => Navigator.pop(sheetContext),
                  child: const Text('Cancel'),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (!mounted || email == null) return;
    setState(() {
      selectedEmail = email;
      step = 1;
    });
  }

  void continueToSetup() {
    final password = passwordController.text;
    if (password.length < 8) {
      _showMessage('Use at least 8 characters for your GC password.');
      return;
    }
    if (password != confirmPasswordController.text) {
      _showMessage('The passwords do not match.');
      return;
    }

    // This is only a UI prototype. Never persist or transmit this password.
    passwordController.clear();
    confirmPasswordController.clear();
    FocusScope.of(context).unfocus();
    setState(() => step = 2);
  }

  void finishSetup() {
    final name = nameController.text.trim();
    final username = usernameController.text.trim().replaceAll(RegExp(r'^@+'), '').replaceAll(RegExp(r'\s+'), '');

    if (name.isEmpty || username.isEmpty) {
      _showMessage('Add a display name and username to continue.');
      return;
    }
    if (username.length < 3) {
      _showMessage('Your username must contain at least 3 characters.');
      return;
    }

    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 420),
        pageBuilder: (_, animation, secondaryAnimation) => HomePage(
          displayName: name,
          username: username,
        ),
        transitionsBuilder: (_, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.025),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void goBack() {
    if (step == 0) return;
    FocusScope.of(context).unfocus();
    setState(() => step -= 1);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: GCApp.background,
      body: Stack(
        children: [
          Positioned(
            top: -120,
            right: -100,
            child: Container(
              width: 310,
              height: 310,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: GCApp.primary.withValues(alpha: 0.12),
                boxShadow: [
                  BoxShadow(
                    color: GCApp.primary.withValues(alpha: 0.12),
                    blurRadius: 100,
                    spreadRadius: 35,
                  ),
                ],
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
                  child: Row(
                    children: [
                      if (step > 0)
                        IconButton(
                          onPressed: goBack,
                          icon: const Icon(Icons.arrow_back_rounded),
                          color: Colors.white70,
                        )
                      else
                        const SizedBox(width: 48),
                      const Spacer(),
                      const Text(
                        'GC',
                        style: TextStyle(
                          color: GCApp.lilac,
                          fontSize: 25,
                          fontWeight: FontWeight.w900,
                          fontStyle: FontStyle.italic,
                          letterSpacing: -1.2,
                        ),
                      ),
                      const Spacer(),
                      const SizedBox(width: 48),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(28, 18, 28, 0),
                  child: Row(
                    children: List.generate(3, (index) {
                      final active = index <= step;
                      return Expanded(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 260),
                          height: 3,
                          margin: EdgeInsets.only(right: index == 2 ? 0 : 7),
                          decoration: BoxDecoration(
                            color: active ? GCApp.lilac : Colors.white12,
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      );
                    }),
                  ),
                ),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 320),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) {
                      final slide = Tween<Offset>(
                        begin: const Offset(0.035, 0),
                        end: Offset.zero,
                      ).animate(animation);
                      return FadeTransition(
                        opacity: animation,
                        child: SlideTransition(position: slide, child: child),
                      );
                    },
                    child: _buildStep(key: ValueKey<int>(step)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep({required Key key}) {
    switch (step) {
      case 0:
        return _buildGoogleStep(key);
      case 1:
        return _buildPasswordStep(key);
      default:
        return _buildProfileStep(key);
    }
  }

  Widget _buildGoogleStep(Key key) {
    return SingleChildScrollView(
      key: key,
      padding: const EdgeInsets.fromLTRB(28, 34, 28, 30),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: MediaQuery.of(context).size.height * 0.60,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 26),
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(23),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFB783FF), Color(0xFF6030C5)],
                ),
                boxShadow: [
                  BoxShadow(color: GCApp.primary.withValues(alpha: 0.32), blurRadius: 28, offset: const Offset(0, 10)),
                ],
              ),
              child: const Icon(Icons.bubble_chart_rounded, color: Colors.white, size: 34),
            ),
            const SizedBox(height: 34),
            const Text(
              'Your people.\nYour place.',
              style: TextStyle(
                fontSize: 38,
                height: 1.08,
                letterSpacing: -1.4,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'A space for conversations, creativity and the moments in between.',
              style: TextStyle(color: Colors.white60, fontSize: 15, height: 1.55),
            ),
            const SizedBox(height: 34),
            SizedBox(
              width: double.infinity,
              height: 56,
              child: FilledButton.icon(
                onPressed: chooseGoogleAccount,
                icon: const Icon(Icons.g_mobiledata_rounded, size: 28),
                label: const Text('Continue with Google', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF171421),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Center(
              child: Text(
                'Google sign-in preview · No account is connected yet',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white38, fontSize: 11),
              ),
            ),
            const SizedBox(height: 32),
            const Center(
              child: Text(
                'By continuing, you agree to use GC respectfully.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white30, fontSize: 11),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPasswordStep(Key key) {
    return SingleChildScrollView(
      key: key,
      padding: const EdgeInsets.fromLTRB(26, 32, 26, 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 18),
          const Icon(Icons.lock_outline_rounded, color: GCApp.lilac, size: 42),
          const SizedBox(height: 26),
          const Text(
            'Create your\nGC password',
            style: TextStyle(fontSize: 34, height: 1.1, fontWeight: FontWeight.w800, letterSpacing: -1),
          ),
          const SizedBox(height: 12),
          Text(
            selectedEmail,
            style: const TextStyle(color: GCApp.lilac, fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          const Text(
            'This is a separate GC password, not your Google password.',
            style: TextStyle(color: Colors.white60, height: 1.5),
          ),
          const SizedBox(height: 26),
          _authField(
            controller: passwordController,
            label: 'Create password',
            hint: 'At least 8 characters',
            obscure: true,
          ),
          const SizedBox(height: 16),
          _authField(
            controller: confirmPasswordController,
            label: 'Confirm password',
            hint: 'Enter it again',
            obscure: true,
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: GCApp.primary.withValues(alpha: 0.09),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: GCApp.primary.withValues(alpha: 0.22)),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline_rounded, color: GCApp.lilac, size: 18),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Prototype only: this screen does not save or send your password. Secure account creation will be added with the backend.',
                    style: TextStyle(color: Colors.white60, fontSize: 12, height: 1.45),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          _authContinueButton('Continue', continueToSetup),
        ],
      ),
    );
  }

  Widget _buildProfileStep(Key key) {
    return SingleChildScrollView(
      key: key,
      padding: const EdgeInsets.fromLTRB(26, 32, 26, 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 18),
          const Icon(Icons.person_add_alt_1_rounded, color: GCApp.lilac, size: 42),
          const SizedBox(height: 26),
          const Text(
            'Make GC\nfeel like you.',
            style: TextStyle(fontSize: 34, height: 1.1, fontWeight: FontWeight.w800, letterSpacing: -1),
          ),
          const SizedBox(height: 12),
          const Text(
            'Set up the basics. You can edit your profile later.',
            style: TextStyle(color: Colors.white60, height: 1.5),
          ),
          const SizedBox(height: 28),
          _authField(controller: nameController, label: 'Display name', hint: 'How people will see you'),
          const SizedBox(height: 16),
          _authField(controller: usernameController, label: 'Username', hint: 'Choose a unique username', prefix: '@'),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: GCApp.surface,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
            ),
            child: const Row(
              children: [
                Icon(Icons.alternate_email_rounded, color: GCApp.lilac),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Your username helps friends find you on GC.',
                    style: TextStyle(color: Colors.white60, fontSize: 12, height: 1.4),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          _authContinueButton('Create my GC profile', finishSetup),
          const SizedBox(height: 12),
          const Center(
            child: Text(
              'You can add a photo and bio later.',
              style: TextStyle(color: Colors.white38, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }

  Widget _authField({
    required TextEditingController controller,
    required String label,
    required String hint,
    bool obscure = false,
    String? prefix,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      autocorrect: false,
      enableSuggestions: !obscure,
      textInputAction: TextInputAction.next,
      style: const TextStyle(color: Colors.white, fontSize: 14),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixText: prefix,
        filled: true,
        fillColor: GCApp.surface,
        labelStyle: const TextStyle(color: Colors.white60),
        hintStyle: const TextStyle(color: Colors.white30, fontSize: 13),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(15), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.06)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: GCApp.lilac, width: 1.2),
        ),
      ),
    );
  }

  Widget _authContinueButton(String label, VoidCallback onPressed) {
    return SizedBox(
      width: double.infinity,
      height: 54,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: GCApp.primary,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  final String displayName;
  final String username;

  const HomePage({
    super.key,
    this.displayName = 'Swarit Dongre',
    this.username = 'swarit',
  });

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int selectedIndex = 1;

  final List<Map<String, dynamic>> chats = [
    {
      'name': 'Alex Morgan', 'message': 'Hey! How are you?', 'time': '10:42', 'initials': 'AM',
      'messages': [
        {'text': 'Hey! How are you?', 'sent': false},
        {'text': 'I am doing great. How about you?', 'sent': true},
        {'text': 'Pretty good! What are you working on?', 'sent': false},
      ],
    },
    {
      'name': 'Design Team', 'message': 'The new design looks great!', 'time': '09:30', 'initials': 'DT',
      'messages': [{'text': 'The new design looks great!', 'sent': false}],
    },
    {
      'name': 'Sam Wilson', 'message': 'See you tomorrow.', 'time': 'Yesterday', 'initials': 'SW',
      'messages': [{'text': 'See you tomorrow.', 'sent': false}],
    },
    {
      'name': 'Project GC', 'message': 'Welcome to the group!', 'time': 'Yesterday', 'initials': 'GC',
      'messages': [{'text': 'Welcome to the group!', 'sent': false}],
    },
  ];

  void openChat(Map<String, dynamic> chat) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => ConversationPage(chat: chat)))
        .then((_) { if (mounted) setState(() {}); });
  }

  void openFriends() {
    Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(
      appBar: const _SimpleAppBar(title: 'Friends'), body: const FriendsPage(),
    )));
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      ChatsPage(chats: chats, onChatTap: openChat),
      HomeFeedPage(onOpenFriends: openFriends),
      const DropPage(),
      const ContentPage(),
      ProfilePage(initialDisplayName: widget.displayName, initialUsername: widget.username),
    ];

    return Scaffold(
      backgroundColor: GCApp.background,
      body: IndexedStack(index: selectedIndex, children: pages),
      bottomNavigationBar: NavigationBar(
        height: 72,
        backgroundColor: const Color(0xFF080914),
        indicatorColor: GCApp.primary.withValues(alpha: 0.16),
        selectedIndex: selectedIndex,
        onDestinationSelected: (index) => setState(() => selectedIndex = index),
        destinations: [
          const NavigationDestination(icon: Icon(Icons.chat_bubble_outline), selectedIcon: Icon(Icons.chat_bubble, color: GCApp.lilac), label: 'Chats'),
          const NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded, color: GCApp.lilac), label: 'Home'),
          NavigationDestination(
            icon: Container(width: 48, height: 48, decoration: BoxDecoration(
              shape: BoxShape.circle, gradient: const LinearGradient(colors: [Color(0xFF9B63F5), Color(0xFF5427B8)]),
              boxShadow: [BoxShadow(color: GCApp.primary.withValues(alpha: 0.45), blurRadius: 18)]),
              child: const Icon(Icons.auto_awesome, color: Colors.white, size: 25)),
            selectedIcon: Container(width: 50, height: 50, decoration: BoxDecoration(
              shape: BoxShape.circle, border: Border.all(color: GCApp.lilac, width: 2),
              gradient: const LinearGradient(colors: [Color(0xFFAD76FF), Color(0xFF6333C9)]),
              boxShadow: [BoxShadow(color: GCApp.primary.withValues(alpha: 0.55), blurRadius: 20)]),
              child: const Icon(Icons.auto_awesome, color: Colors.white, size: 26)), label: 'Drop'),
          const NavigationDestination(icon: Icon(Icons.play_circle_outline), selectedIcon: Icon(Icons.play_circle_fill, color: GCApp.lilac), label: 'Content'),
          const NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person, color: GCApp.lilac), label: 'Profile'),
        ],
      ),
    );
  }
}

class _SimpleAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  const _SimpleAppBar({required this.title});
  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);
  @override
  Widget build(BuildContext context) => AppBar(title: Text(title), backgroundColor: GCApp.background);
}

class HomeFeedPage extends StatefulWidget {
  final VoidCallback onOpenFriends;
  const HomeFeedPage({super.key, required this.onOpenFriends});

  @override
  State<HomeFeedPage> createState() => _HomeFeedPageState();
}

class _HomeFeedPageState extends State<HomeFeedPage> {
  final Set<int> likedPosts = {};
  final Set<int> savedPosts = {};
  final Map<int, List<Map<String, String>>> postComments = {
    0: [
      {'name': 'Aarav', 'handle': '@aarav.exe', 'text': 'This edit is beautiful 💜'},
      {'name': 'Tanya', 'handle': '@tanya.jpg', 'text': 'The song choice is perfect!'},
      {'name': 'You', 'handle': '@you', 'text': 'The colours came together so well.'},
    ],
    1: [
      {'name': 'Riya', 'handle': '@riya._', 'text': 'Season 07 is so good 😭'},
      {'name': 'Kunal', 'handle': '@kunal', 'text': 'That last drop was unreal.'},
    ],
  };

  final List<Map<String, String>> stories = const [
    {'name': 'You', 'kind': 'add'},
    {'name': 'Aarav', 'kind': 'person'},
    {'name': 'Riya', 'kind': 'person'},
    {'name': 'Dev', 'kind': 'person'},
    {'name': 'Tanya', 'kind': 'sky'},
    {'name': 'Kunal', 'kind': 'forest'},
  ];

  Future<void> openComments(int id, String postName) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: .68),
      builder: (_) => _CommentsSheet(
        postName: postName,
        initialComments: List<Map<String, String>>.from(postComments[id] ?? const []),
        onCommentsChanged: (comments) {
          if (mounted) setState(() => postComments[id] = comments);
        },
      ),
    );
  }

  void sharePost(String name, String message) {
    Clipboard.setData(ClipboardData(text: '$name on GC: $message'));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Post text copied. You can share it anywhere.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _homeHeader(context)),
          SliverToBoxAdapter(child: _stories()),
          SliverToBoxAdapter(child: _dailyDrop(context)),
          SliverToBoxAdapter(
            child: _postCard(
              0, 'Riya', '@riya._',
              'Just finished my favourite song edit after so long...\nhow’s it? 💜',
              'Night Changes', true, 842, 64,
            ),
          ),
          SliverToBoxAdapter(
            child: _postCard(
              1, 'Dev', '@devlmao',
              'this season is actually insane 😭\nthe themes, the drops, the vibes... everything is just different this time.',
              'SEASON 07 · THE ECHOES', false, 1204, 89,
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
    );
  }

  Widget _homeHeader(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(20, 10, 16, 18),
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF21132F), Color(0xFF11101F), GCApp.background],
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          const Expanded(
            child: Text('GC', style: TextStyle(
              fontSize: 38, fontWeight: FontWeight.w900,
              fontStyle: FontStyle.italic, color: GCApp.lilac, letterSpacing: -2,
            )),
          ),
          IconButton(
            onPressed: widget.onOpenFriends,
            icon: const Icon(Icons.people_outline, color: GCApp.lilac),
          ),
          IconButton(
            onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Notifications will be connected later.')),
            ),
            icon: const Icon(Icons.notifications_none, color: Colors.white),
          ),
        ]),
        const SizedBox(height: 12),
        Container(
          height: 178,
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: GCApp.lilac.withValues(alpha: .18)),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF3B2457), Color(0xFF171629), Color(0xFF10111F)],
            ),
            boxShadow: [BoxShadow(color: GCApp.primary.withValues(alpha: .12), blurRadius: 25)],
          ),
          child: Stack(children: [
            Positioned(
              right: 8, top: 0,
              child: Icon(Icons.nightlight_round, size: 76, color: GCApp.lilac.withValues(alpha: .12)),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Good morning,', style: TextStyle(color: Colors.white70, fontSize: 15)),
                const Text('Swarit ✦', style: TextStyle(fontSize: 27, fontWeight: FontWeight.bold)),
                const Text('Better days. Same chaos.', style: TextStyle(color: Colors.white70, fontSize: 13)),
                const Spacer(),
                Row(children: [
                  const Icon(Icons.emoji_events, color: Color(0xFFFFD18A), size: 22),
                  const SizedBox(width: 8),
                  const Text('GC Rank  #184', style: TextStyle(fontWeight: FontWeight.w600)),
                  const Spacer(),
                  Container(width: 1, height: 34, color: Colors.white24),
                  const SizedBox(width: 12),
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Season 07', style: TextStyle(color: Colors.white70, fontSize: 12)),
                      Text('#21', style: TextStyle(color: GCApp.lilac, fontWeight: FontWeight.bold, fontSize: 18)),
                      Text('Ends in 2d', style: TextStyle(color: Colors.white54, fontSize: 10)),
                    ],
                  ),
                ]),
              ],
            ),
          ]),
        ),
      ],
    ),
  );

  Widget _stories() => SizedBox(
    height: 126,
    child: ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      scrollDirection: Axis.horizontal,
      itemCount: stories.length,
      separatorBuilder: (_, _) => const SizedBox(width: 15),
      itemBuilder: (context, index) {
        final story = stories[index];
        final isYou = story['kind'] == 'add';
        return SizedBox(
          width: 66,
          child: Column(children: [
            Container(
              width: 62, height: 62, padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: index.isEven ? GCApp.lilac : const Color(0xFF9D72E8), width: 2),
              ),
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF28223D),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft, end: Alignment.bottomRight,
                    colors: isYou
                        ? [GCApp.surface, GCApp.background]
                        : [const Color(0xFF573B79), const Color(0xFF17182C)],
                  ),
                ),
                child: Icon(
                  isYou ? Icons.add : (story['kind'] == 'forest' ? Icons.forest : Icons.person),
                  color: GCApp.lilac, size: 27,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(story['name']!, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12)),
          ]),
        );
      },
    ),
  );

  Widget _dailyDrop(BuildContext context) => Container(
    margin: const EdgeInsets.fromLTRB(16, 4, 16, 18),
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: GCApp.primary.withValues(alpha: .25)),
      gradient: const LinearGradient(
        begin: Alignment.topLeft, end: Alignment.bottomRight,
        colors: [Color(0xFF2B1C48), Color(0xFF111322), Color(0xFF17132A)],
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          const Icon(Icons.timer_outlined, color: Color(0xFFFFD69A)),
          const SizedBox(width: 8),
          const Text('DAILY DROP', style: TextStyle(color: GCApp.lilac, fontWeight: FontWeight.bold, letterSpacing: 1)),
          const Spacer(),
          const Text('14h 23m left', style: TextStyle(color: Colors.white54, fontSize: 11)),
        ]),
        const SizedBox(height: 20),
        const Text('Find the hidden pattern', style: TextStyle(fontSize: 23, fontWeight: FontWeight.w700, fontStyle: FontStyle.italic)),
        const SizedBox(height: 6),
        const Text('Look closely... it’s not what you think.', style: TextStyle(color: Colors.white70)),
        const SizedBox(height: 18),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 10,
          children: [
            FilledButton.icon(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DropPage())),
              icon: const Icon(Icons.chevron_right),
              label: const Text('View challenge'),
              style: FilledButton.styleFrom(
                backgroundColor: GCApp.lilac,
                foregroundColor: const Color(0xFF21152F),
              ),
            ),
            const Icon(Icons.auto_awesome, size: 42, color: Color(0xFFB887FF)),
          ],
        ),
      ],
    ),
  );

  Widget _postCard(
    int id, String name, String handle, String message,
    String mediaTitle, bool music, int baseLikes, int baseComments,
  ) {
    final isLiked = likedPosts.contains(id);
    final isSaved = savedPosts.contains(id);
    final commentCount = baseComments + (postComments[id]?.length ?? 0) -
        (id == 0 ? 3 : 2);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: isSaved ? const Color(0xFF17152A) : const Color(0xFF101321),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: isSaved
            ? GCApp.lilac.withValues(alpha: .28)
            : Colors.white.withValues(alpha: .07)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const CircleAvatar(
              radius: 21,
              backgroundColor: Color(0xFF48316B),
              child: Icon(Icons.person, color: GCApp.lilac),
            ),
            const SizedBox(width: 10),
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$name ✦', style: const TextStyle(fontWeight: FontWeight.bold)),
                Text('$handle  ·  2h', style: const TextStyle(color: Colors.white54, fontSize: 11)),
              ],
            )),
            IconButton(
              tooltip: isSaved ? 'Unsave post' : 'Save post',
              onPressed: () => setState(() {
                if (isSaved) {
                  savedPosts.remove(id);
                } else {
                  savedPosts.add(id);
                }
              }),
              icon: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: child),
                child: Icon(
                  isSaved ? Icons.bookmark : Icons.bookmark_border,
                  key: ValueKey(isSaved),
                  color: isSaved ? GCApp.lilac : Colors.white54,
                ),
              ),
            ),
            const Icon(Icons.more_horiz, color: Colors.white54),
          ]),
          const SizedBox(height: 14),
          Text(message, style: const TextStyle(height: 1.45)),
          const SizedBox(height: 13),
          Container(
            height: 150,
            width: double.infinity,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: LinearGradient(
                begin: Alignment.topLeft, end: Alignment.bottomRight,
                colors: music
                    ? [const Color(0xFF563A78), const Color(0xFF20243D), const Color(0xFFB05B91)]
                    : [const Color(0xFF322354), const Color(0xFF151A31)],
              ),
            ),
            child: Stack(children: [
              Positioned(
                right: 18, top: 15,
                child: Icon(music ? Icons.graphic_eq : Icons.auto_awesome, size: 46, color: Colors.white24),
              ),
              Align(
                alignment: Alignment.bottomLeft,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(mediaTitle, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white)),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 10),
          Row(children: [
            IconButton(
              tooltip: isLiked ? 'Unlike post' : 'Like post',
              onPressed: () => setState(() {
                if (isLiked) {
                  likedPosts.remove(id);
                } else {
                  likedPosts.add(id);
                }
              }),
              icon: AnimatedScale(
                scale: isLiked ? 1.18 : 1,
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutBack,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: child),
                  child: Icon(
                    isLiked ? Icons.favorite : Icons.favorite_border,
                    key: ValueKey(isLiked),
                    color: isLiked ? const Color(0xFFFF7AAE) : Colors.white70,
                  ),
                ),
              ),
            ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: Text('${baseLikes + (isLiked ? 1 : 0)}',
                key: ValueKey(baseLikes + (isLiked ? 1 : 0)),
                style: const TextStyle(color: Colors.white70)),
            ),
            IconButton(
              tooltip: 'Comments',
              onPressed: () => openComments(id, name),
              icon: const Icon(Icons.mode_comment_outlined, color: Colors.white70),
            ),
            GestureDetector(
              onTap: () => openComments(id, name),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
                child: Text('$commentCount', style: const TextStyle(color: Colors.white70)),
              ),
            ),
            const Spacer(),
            IconButton(
              tooltip: 'Copy post text to share',
              onPressed: () => sharePost(name, message),
              icon: const Icon(Icons.share_outlined, color: Colors.white70),
            ),
          ]),
          if (isSaved)
            const Padding(
              padding: EdgeInsets.only(left: 8, bottom: 3),
              child: Text('Saved to your collection', style: TextStyle(color: GCApp.lilac, fontSize: 11)),
            ),
        ],
      ),
    );
  }
}

class _CommentsSheet extends StatefulWidget {
  final String postName;
  final List<Map<String, String>> initialComments;
  final ValueChanged<List<Map<String, String>>> onCommentsChanged;

  const _CommentsSheet({required this.postName, required this.initialComments, required this.onCommentsChanged});

  @override
  State<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<_CommentsSheet> {
  late final TextEditingController controller;
  late final List<Map<String, String>> comments;

  @override
  void initState() {
    super.initState();
    controller = TextEditingController();
    comments = List<Map<String, String>>.from(widget.initialComments);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void addComment() {
    final value = controller.text.trim();
    if (value.isEmpty) return;
    setState(() => comments.add({'name': 'You', 'handle': '@you', 'text': value}));
    widget.onCommentsChanged(List<Map<String, String>>.from(comments));
    controller.clear();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: .78,
      minChildSize: .42,
      maxChildSize: .94,
      expand: false,
      builder: (context, scrollController) => Container(
        decoration: const BoxDecoration(
          color: Color(0xFF111321),
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(top: BorderSide(color: Color(0x334B3A70))),
        ),
        child: Column(children: [
          const SizedBox(height: 11),
          Container(width: 42, height: 4, decoration: BoxDecoration(
            color: Colors.white30, borderRadius: BorderRadius.circular(10),
          )),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 17, 12, 14),
            child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('CONVERSATION', style: TextStyle(
                  color: GCApp.lilac, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1,
                )),
                const SizedBox(height: 4),
                Text('Comments on ${widget.postName}', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
              ])),
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.keyboard_arrow_down_rounded)),
            ]),
          ),
          const Divider(height: 1, color: Colors.white12),
          Expanded(child: comments.isEmpty
            ? const Center(child: Text('No comments yet. Start the conversation.', style: TextStyle(color: Colors.white60)))
            : ListView.builder(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
                itemCount: comments.length,
                itemBuilder: (context, index) {
                  final comment = comments[index];
                  final isYou = comment['name'] == 'You';
                  return TweenAnimationBuilder<double>(
                    key: ValueKey('comment-$index-${comment['text']}'),
                    tween: Tween(begin: 0, end: 1),
                    duration: Duration(milliseconds: 220 + (index.clamp(0, 5) * 35).toInt()),
                    curve: Curves.easeOutCubic,
                    builder: (context, value, child) => Opacity(
                      opacity: value,
                      child: Transform.translate(offset: Offset(0, 10 * (1 - value)), child: child),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 19),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        CircleAvatar(radius: 18, backgroundColor: isYou ? const Color(0xFF67449A) : const Color(0xFF29263D),
                          child: Icon(isYou ? Icons.person : Icons.person_outline, size: 19, color: GCApp.lilac)),
                        const SizedBox(width: 11),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Text(comment['name'] ?? 'User', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                            const SizedBox(width: 7),
                            Expanded(child: Text(comment['handle'] ?? '', overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white38, fontSize: 11))),
                            if (isYou) const Text('YOU', style: TextStyle(color: GCApp.lilac, fontSize: 9, fontWeight: FontWeight.bold)),
                          ]),
                          const SizedBox(height: 5),
                          Text(comment['text'] ?? '', style: const TextStyle(height: 1.4, color: Color(0xFFE7E4F0))),
                        ])),
                      ]),
                    ),
                  );
                },
              )),
          const Divider(height: 1, color: Colors.white12),
          Padding(
            padding: EdgeInsets.fromLTRB(14, 11, 14, 12 + MediaQuery.of(context).padding.bottom),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              const CircleAvatar(radius: 17, backgroundColor: Color(0xFF67449A),
                child: Icon(Icons.person, size: 18, color: GCApp.lilac)),
              const SizedBox(width: 9),
              Expanded(child: TextField(
                controller: controller,
                minLines: 1,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: 'Write a comment...', filled: true, fillColor: const Color(0xFF090B15),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => addComment(),
              )),
              const SizedBox(width: 7),
              AnimatedScale(
                scale: controller.text.trim().isEmpty ? .9 : 1,
                duration: const Duration(milliseconds: 160),
                child: IconButton.filled(
                  onPressed: addComment,
                  style: IconButton.styleFrom(backgroundColor: GCApp.primary, foregroundColor: Colors.white),
                  icon: const Icon(Icons.arrow_upward_rounded, size: 19),
                  tooltip: 'Post comment',
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class DropPage extends StatelessWidget {
  const DropPage({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 104,
                  height: 104,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [Color(0xFFB27AFF), Color(0xFF5426B7)],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: GCApp.primary.withValues(alpha: .4),
                        blurRadius: 28,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.auto_awesome,
                    size: 48,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 24),
                const Text(
                  'Your Daily Drop',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                  'A new challenge. A fresh spark. Something to discover every day.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white60, height: 1.5),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (dialogContext) => AlertDialog(
                      backgroundColor: GCApp.surface,
                      title: const Text('Daily Drop'),
                      content: const Text(
                        'The daily challenge system will be connected in a later stage.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(dialogContext),
                          child: const Text('Close'),
                        ),
                      ],
                    ),
                  ),
                  child: const Text('Explore today’s drop'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ContentPage extends StatefulWidget {
  const ContentPage({super.key});

  @override
  State<ContentPage> createState() => _ContentPageState();
}

class _ContentPageState extends State<ContentPage> {
  final TextEditingController searchController = TextEditingController();
  String selectedCategory = 'For you';

  static const List<String> categories = [
    'For you',
    'Trending',
    'Music',
    'Visual edits',
    'Community',
  ];

  static const List<Map<String, dynamic>> contentItems = [
    {
      'title': 'Visual edits',
      'subtitle': 'Creative videos and edits',
      'category': 'Visual edits',
      'icon': Icons.movie_creation_outlined,
      'colors': [Color(0xFF553B7B), Color(0xFF21182F)],
      'tag': 'CREATIVITY',
    },
    {
      'title': 'Music',
      'subtitle': 'Sounds shared by the community',
      'category': 'Music',
      'icon': Icons.music_note_rounded,
      'colors': [Color(0xFF74436F), Color(0xFF25182F)],
      'tag': 'LISTEN',
    },
    {
      'title': 'Community',
      'subtitle': 'People, discussions and moments',
      'category': 'Community',
      'icon': Icons.people_alt_outlined,
      'colors': [Color(0xFF344A70), Color(0xFF171D32)],
      'tag': 'CONNECT',
    },
    {
      'title': 'Discover',
      'subtitle': 'Find something unexpected',
      'category': 'Trending',
      'icon': Icons.auto_awesome,
      'colors': [Color(0xFF634C91), Color(0xFF1D1830)],
      'tag': 'EXPLORE',
    },
  ];

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = searchController.text.trim().toLowerCase();
    final filteredItems = contentItems.where((item) {
      final matchesSearch = (item['title'] as String).toLowerCase().contains(query) ||
          (item['subtitle'] as String).toLowerCase().contains(query);
      final matchesCategory = selectedCategory == 'For you' ||
          (selectedCategory == 'Trending' && item['category'] == 'Trending') ||
          item['category'] == selectedCategory;
      return matchesSearch && matchesCategory;
    }).toList();

    return SafeArea(
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Content',
                      style: TextStyle(fontSize: 30, fontWeight: FontWeight.bold),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: Icon(Icons.auto_awesome, color: GCApp.lilac),
                  ),
                ],
              ),
            ),
          ),
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Text(
                'Stories, edits, sounds and moments from your community.',
                style: TextStyle(color: Colors.white60, height: 1.4),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: TextField(
                controller: searchController,
                onChanged: (_) => setState(() {}),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search content',
                  prefixIcon: const Icon(Icons.search, color: GCApp.lilac),
                  filled: true,
                  fillColor: GCApp.surface,
                  contentPadding: const EdgeInsets.symmetric(vertical: 13),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 48,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                scrollDirection: Axis.horizontal,
                itemCount: categories.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final category = categories[index];
                  final selected = selectedCategory == category;
                  return ChoiceChip(
                    label: Text(category),
                    selected: selected,
                    onSelected: (_) => setState(() => selectedCategory = category),
                    backgroundColor: GCApp.surface,
                    selectedColor: GCApp.primary.withValues(alpha: 0.42),
                    labelStyle: TextStyle(
                      color: selected ? Colors.white : Colors.white70,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                    ),
                    side: BorderSide(
                      color: selected ? GCApp.lilac.withValues(alpha: 0.55) : Colors.white12,
                    ),
                    showCheckmark: false,
                  );
                },
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
            sliver: filteredItems.isEmpty
                ? const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 36),
                      child: Center(
                        child: Text(
                          'No content found.',
                          style: TextStyle(color: Colors.white54),
                        ),
                      ),
                    ),
                  )
                : SliverGrid(
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 230,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      mainAxisExtent: 188,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final item = filteredItems[index];
                        return _ContentTile(
                          title: item['title'] as String,
                          subtitle: item['subtitle'] as String,
                          tag: item['tag'] as String,
                          icon: item['icon'] as IconData,
                          colors: item['colors'] as List<Color>,
                        );
                      },
                      childCount: filteredItems.length,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _ContentTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final String tag;
  final IconData icon;
  final List<Color> colors;

  const _ContentTile({
    required this.title,
    required this.subtitle,
    required this.tag,
    required this.icon,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
        border: Border.all(color: Colors.white.withValues(alpha: .08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Align(
            alignment: Alignment.topRight,
            child: Icon(icon, size: 30, color: GCApp.lilac),
          ),
          const Spacer(),
          Text(
            tag,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white60,
              fontSize: 9,
              letterSpacing: 1.2,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white70, fontSize: 11, height: 1.25),
          ),
        ],
      ),
    );
  }
}

class ChatsPage extends StatelessWidget {
  final List<Map<String, dynamic>> chats;
  final Function(Map<String, dynamic>) onChatTap;

  const ChatsPage({
    super.key,
    required this.chats,
    required this.onChatTap,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
            child: TextField(
              decoration: InputDecoration(
                hintText: 'Search conversations',
                hintStyle: const TextStyle(color: Colors.white38),
                prefixIcon: const Icon(
                  Icons.search,
                  color: GCApp.lilac,
                ),
                filled: true,
                fillColor: GCApp.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
                contentPadding:
                    const EdgeInsets.symmetric(vertical: 15),
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              'Messages',
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: chats.length,
              separatorBuilder: (_, _) =>
                  const SizedBox(height: 5),
              itemBuilder: (context, index) {
                final chat = chats[index];
                final messages = chat['messages'] as List;
                final lastMessage = messages.isNotEmpty
                    ? messages.last['text'] as String
                    : chat['message'] as String;

                return ChatTile(
                  name: chat['name'] as String,
                  message: lastMessage,
                  time: chat['time'] as String,
                  initials: chat['initials'] as String,
                  onTap: () => onChatTap(chat),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class ChatTile extends StatelessWidget {
  final String name;
  final String message;
  final String time;
  final String initials;
  final VoidCallback onTap;

  const ChatTile({
    super.key,
    required this.name,
    required this.message,
    required this.time,
    required this.initials,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 5,
      ),
      leading: CircleAvatar(
        radius: 25,
        backgroundColor: GCApp.primary.withValues(alpha: 0.2),
        child: Text(
          initials,
          style: const TextStyle(
            color: GCApp.lilac,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      title: Text(
        name,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(
        message,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Colors.white54),
      ),
      trailing: Text(
        time,
        style: const TextStyle(
          color: Colors.white38,
          fontSize: 11,
        ),
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      onTap: onTap,
    );
  }
}

class ConversationPage extends StatefulWidget {
  final Map<String, dynamic> chat;

  const ConversationPage({
    super.key,
    required this.chat,
  });

  @override
  State<ConversationPage> createState() => _ConversationPageState();
}

class _ConversationPageState extends State<ConversationPage> {
  final TextEditingController messageController =
      TextEditingController();
  final ScrollController scrollController = ScrollController();

  late List<Map<String, dynamic>> messages;

  @override
  void initState() {
    super.initState();
    messages = List<Map<String, dynamic>>.from(
      widget.chat['messages'] as List,
    );
  }

  void sendMessage() {
    final text = messageController.text.trim();

    if (text.isEmpty) return;

    setState(() {
      messages.add({
        'text': text,
        'sent': true,
      });

      widget.chat['messages'] = messages;
      widget.chat['message'] = text;
    });

    messageController.clear();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scrollController.hasClients) {
        scrollController.animateTo(
          scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  void dispose() {
    messageController.dispose();
    scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.chat['name'] as String;
    final initials = widget.chat['initials'] as String;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: GCApp.background,
        titleSpacing: 0,
        title: Row(
          children: [
            CircleAvatar(
              radius: 19,
              backgroundColor:
                  GCApp.primary.withValues(alpha: 0.2),
              child: Text(
                initials,
                style: const TextStyle(
                  color: GCApp.lilac,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                name,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: () {},
            icon: const Icon(
              Icons.more_vert,
              color: GCApp.lilac,
            ),
          ),
        ],
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFF111020),
              GCApp.background,
              Color(0xFF100D1D),
            ],
          ),
        ),
        child: Column(
          children: [
            Expanded(
              child: ListView.builder(
                controller: scrollController,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 20,
                ),
                itemCount: messages.length,
                itemBuilder: (context, index) {
                  final message = messages[index];
                  final isSent = message['sent'] as bool;

                  return Align(
                    alignment: isSent
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: Container(
                      constraints: BoxConstraints(
                        maxWidth:
                            MediaQuery.of(context).size.width * 0.76,
                      ),
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        gradient: isSent
                            ? const LinearGradient(
                                colors: [
                                  Color(0xFF7542D8),
                                  Color(0xFF9B68F5),
                                ],
                              )
                            : null,
                        color: isSent ? null : GCApp.surface,
                        borderRadius: BorderRadius.only(
                          topLeft: const Radius.circular(18),
                          topRight: const Radius.circular(18),
                          bottomLeft: Radius.circular(
                            isSent ? 18 : 5,
                          ),
                          bottomRight: Radius.circular(
                            isSent ? 5 : 18,
                          ),
                        ),
                        boxShadow: isSent
                            ? [
                                BoxShadow(
                                  color: GCApp.primary.withValues(
                                    alpha: 0.18,
                                  ),
                                  blurRadius: 15,
                                  spreadRadius: 1,
                                ),
                              ]
                            : [],
                      ),
                      child: Text(
                        message['text'] as String,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          height: 1.4,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
              decoration: BoxDecoration(
                color: GCApp.background.withValues(alpha: 0.95),
                border: const Border(
                  top: BorderSide(
                    color: Color(0xFF29253A),
                    width: 0.6,
                  ),
                ),
              ),
              child: SafeArea(
                top: false,
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: messageController,
                        minLines: 1,
                        maxLines: 5,
                        textCapitalization:
                            TextCapitalization.sentences,
                        onSubmitted: (_) => sendMessage(),
                        decoration: InputDecoration(
                          hintText: 'Message...',
                          hintStyle:
                              const TextStyle(color: Colors.white38),
                          filled: true,
                          fillColor: GCApp.surface,
                          contentPadding:
                              const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 13,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(25),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [
                            Color(0xFF7542D8),
                            Color(0xFFAA7BFF),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: [
                          BoxShadow(
                            color: GCApp.primary.withValues(
                              alpha: 0.3,
                            ),
                            blurRadius: 12,
                          ),
                        ],
                      ),
                      child: IconButton(
                        onPressed: sendMessage,
                        icon: const Icon(
                          Icons.send_rounded,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class FriendsPage extends StatefulWidget {
  const FriendsPage({super.key});

  @override
  State<FriendsPage> createState() => _FriendsPageState();
}

class _FriendsPageState extends State<FriendsPage> {
  final TextEditingController searchController =
      TextEditingController();

  final List<Map<String, dynamic>> friends = [
    {'name': 'Alex Morgan', 'initials': 'AM', 'status': 'Online'},
    {'name': 'Sam Wilson', 'initials': 'SW', 'status': 'Away'},
  ];

  final List<Map<String, String>> requests = [
    {'name': 'Jordan Lee', 'initials': 'JL'},
    {'name': 'Taylor Reed', 'initials': 'TR'},
  ];

  final List<Map<String, String>> suggestions = [
    {'name': 'Jamie Parker', 'initials': 'JP'},
    {'name': 'Casey Brown', 'initials': 'CB'},
    {'name': 'Riley Smith', 'initials': 'RS'},
  ];

  final Set<String> sentRequests = {};

  String searchQuery = '';

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  void acceptRequest(int index) {
    final request = requests[index];

    setState(() {
      friends.add({
        'name': request['name']!,
        'initials': request['initials']!,
        'status': 'Offline',
      });

      requests.removeAt(index);
    });
  }

  void declineRequest(int index) {
    setState(() {
      requests.removeAt(index);
    });
  }

  void sendRequest(String name) {
    setState(() {
      sentRequests.add(name);
    });
  }

  void openConversation(Map<String, dynamic> friend) {
    final chat = {
      'name': friend['name'],
      'initials': friend['initials'],
      'message': 'Start a conversation',
      'time': '',
      'messages': <Map<String, dynamic>>[],
    };

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ConversationPage(chat: chat),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filteredFriends = friends.where((friend) {
      return (friend['name'] as String)
          .toLowerCase()
          .contains(searchQuery);
    }).toList();

    final filteredSuggestions = suggestions.where((person) {
      return person['name']!
              .toLowerCase()
              .contains(searchQuery) &&
          !sentRequests.contains(person['name']);
    }).toList();

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          TextField(
            controller: searchController,
            onChanged: (value) {
              setState(() {
                searchQuery = value.trim().toLowerCase();
              });
            },
            decoration: InputDecoration(
              hintText: 'Search people',
              hintStyle: const TextStyle(color: Colors.white38),
              prefixIcon: const Icon(
                Icons.search,
                color: GCApp.lilac,
              ),
              filled: true,
              fillColor: GCApp.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
          ),

          const SizedBox(height: 28),

          _sectionTitle('Friend requests', requests.length),

          if (requests.isEmpty)
             _emptyMessage('No pending friend requests.')
          else
            ...List.generate(requests.length, (index) {
              final request = requests[index];

              return _requestCard(
                name: request['name']!,
                initials: request['initials']!,
                onAccept: () => acceptRequest(index),
                onDecline: () => declineRequest(index),
              );
            }),

          const SizedBox(height: 28),

          _sectionTitle('Your friends', friends.length),

          if (filteredFriends.isEmpty)
             _emptyMessage('No matching friends found.')
          else
            ...filteredFriends.map((friend) {
              return ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  vertical: 5,
                  horizontal: 4,
                ),
                leading: _avatar(friend['initials'] as String),
                title: Text(
                  friend['name'] as String,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  friend['status'] as String,
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 12,
                  ),
                ),
                trailing: const Icon(
                  Icons.chat_bubble_outline,
                  color: GCApp.lilac,
                ),
                onTap: () => openConversation(friend),
              );
            }),

          const SizedBox(height: 28),

          _sectionTitle('People you may know', null),

          if (filteredSuggestions.isEmpty)
             _emptyMessage('No more suggestions found.')
          else
            ...filteredSuggestions.map((person) {
              final name = person['name']!;

              return ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  vertical: 5,
                  horizontal: 4,
                ),
                leading: _avatar(person['initials']!),
                title: Text(
                  name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                trailing: TextButton(
                  onPressed: () => sendRequest(name),
                  child: const Text('Add'),
                ),
              );
            }),

          if (sentRequests.isNotEmpty) ...[
            const SizedBox(height: 20),
            const Text(
              'Requests sent',
              style: TextStyle(
                color: GCApp.lilac,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            ...sentRequests.map((name) {
              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.person_outline,
                  color: GCApp.lilac,
                ),
                title: Text(name),
                trailing: const Text(
                  'Pending',
                  style: TextStyle(color: Colors.white54),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _sectionTitle(String title, int? count) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.bold,
            ),
          ),
          if (count != null) ...[
            const SizedBox(width: 9),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 9,
                vertical: 3,
              ),
              decoration: BoxDecoration(
                color: GCApp.primary.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                '$count',
                style: const TextStyle(
                  color: GCApp.lilac,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _avatar(String initials) {
    return CircleAvatar(
      radius: 23,
      backgroundColor: GCApp.primary.withValues(alpha: 0.2),
      child: Text(
        initials,
        style: const TextStyle(
          color: GCApp.lilac,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _emptyMessage(String message) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Text(
        message,
        style: const TextStyle(color: Colors.white54),
      ),
    );
  }

  Widget _requestCard({
    required String name,
    required String initials,
    required VoidCallback onAccept,
    required VoidCallback onDecline,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: GCApp.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: GCApp.primary.withValues(alpha: 0.12),
        ),
      ),
      child: Row(
        children: [
          _avatar(initials),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              name,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            onPressed: onDecline,
            icon: const Icon(
              Icons.close,
              color: Colors.white54,
            ),
          ),
          IconButton(
            onPressed: onAccept,
            icon: const Icon(
              Icons.check_circle,
              color: GCApp.lilac,
            ),
          ),
        ],
      ),
    );
  }
}


class ProfilePage extends StatefulWidget {
  final String initialDisplayName;
  final String initialUsername;

  const ProfilePage({
    super.key,
    this.initialDisplayName = 'Swarit Dongre',
    this.initialUsername = 'swarit',
  });

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  late String displayName = widget.initialDisplayName;
  late String username = '@${widget.initialUsername.replaceFirst('@', '')}';
  String bio = 'Building things, exploring ideas, and creating with GC.';

  Future<void> editProfile() async {
    final result = await showDialog<_ProfileDraft>(
      context: context,
      builder: (_) => _EditProfileDialog(
        displayName: displayName,
        username: username.replaceFirst('@', ''),
        bio: bio,
      ),
    );

    if (!mounted || result == null) return;
    final newName = result.name.trim();
    final newUsername = result.username.trim().replaceAll(RegExp(r'\s+'), '');
    final newBio = result.bio.trim();
    if (newName.isEmpty || newUsername.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Name and username cannot be empty.')),
      );
      return;
    }
    setState(() {
      displayName = newName;
      username = '@$newUsername';
      bio = newBio;
    });
  }

  void showAccountInfo() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: GCApp.surface,
        title: const Text('Account information'),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Account type: Personal'),
            SizedBox(height: 10),
            Text('Status: Local prototype'),
            SizedBox(height: 10),
            Text('Authentication: Not connected'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void showSettings() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: GCApp.surface,
        title: const Text('Settings'),
        content: const Text(
          'Settings will be available in a later GC development stage.',
          style: TextStyle(color: Colors.white70, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> confirmLogOut() async {
    final shouldLogOut = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: GCApp.surface,
        title: const Text('Log out?'),
        content: const Text(
          'Authentication is not connected yet, so this is only a preview.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Okay'),
          ),
        ],
      ),
    );

    if (shouldLogOut == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Log out will be enabled when authentication is added.'),
        ),
      );
    }
  }

  Widget profileOption({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: GCApp.primary.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Icon(icon, color: GCApp.lilac, size: 21),
        ),
        title: Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(color: Colors.white54, fontSize: 12),
        ),
        trailing: const Icon(
          Icons.chevron_right,
          color: Colors.white38,
        ),
        onTap: onTap,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 30),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF282044),
                  Color(0xFF171625),
                  Color(0xFF171625),
                ],
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: GCApp.primary.withValues(alpha: 0.22),
              ),
            ),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: GCApp.lilac.withValues(alpha: 0.8),
                      width: 2,
                    ),
                  ),
                  child: CircleAvatar(
                    radius: 42,
                    backgroundColor: GCApp.primary.withValues(alpha: 0.25),
                    child: Text(
                      displayName
                          .trim()
                          .split(RegExp(r'\s+'))
                          .where((part) => part.isNotEmpty)
                          .take(2)
                          .map((part) => part[0].toUpperCase())
                          .join(),
                      style: const TextStyle(
                        color: GCApp.lilac,
                        fontSize: 25,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 15),
                Text(
                  displayName,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  username,
                  style: const TextStyle(
                    color: GCApp.lilac,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 13),
                Text(
                  bio,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white70,
                    height: 1.45,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: editProfile,
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('Edit profile'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: GCApp.lilac,
                      side: BorderSide(
                        color: GCApp.lilac.withValues(alpha: 0.45),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          const Padding(
            padding: EdgeInsets.only(left: 4, bottom: 10),
            child: Text(
              'Account',
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: GCApp.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.04),
              ),
            ),
            child: Column(
              children: [
                profileOption(
                  icon: Icons.person_outline,
                  title: 'Account information',
                  subtitle: 'View your account status',
                  onTap: showAccountInfo,
                ),
                Divider(
                  height: 1,
                  indent: 68,
                  color: Colors.white.withValues(alpha: 0.06),
                ),
                profileOption(
                  icon: Icons.settings_outlined,
                  title: 'Settings',
                  subtitle: 'Preferences and app settings',
                  onTap: showSettings,
                ),
                Divider(
                  height: 1,
                  indent: 68,
                  color: Colors.white.withValues(alpha: 0.06),
                ),
                profileOption(
                  icon: Icons.help_outline,
                  title: 'Help and support',
                  subtitle: 'Support options will be added later',
                  onTap: showSettings,
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: confirmLogOut,
            icon: const Icon(Icons.logout, size: 18),
            label: const Text('Log out'),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFFF8A9A),
              side: BorderSide(
                color: const Color(0xFFFF8A9A).withValues(alpha: 0.35),
              ),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          const SizedBox(height: 18),
          const Center(
            child: Text(
              'GC • Your space, your conversations',
              style: TextStyle(
                color: Colors.white30,
                fontSize: 11,
                letterSpacing: 0.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileDraft {
  final String name;
  final String username;
  final String bio;
  const _ProfileDraft(this.name, this.username, this.bio);
}

class _EditProfileDialog extends StatefulWidget {
  final String displayName;
  final String username;
  final String bio;
  const _EditProfileDialog({required this.displayName, required this.username, required this.bio});
  @override
  State<_EditProfileDialog> createState() => _EditProfileDialogState();
}

class _EditProfileDialogState extends State<_EditProfileDialog> {
  late final TextEditingController nameController;
  late final TextEditingController usernameController;
  late final TextEditingController bioController;

  @override
  void initState() {
    super.initState();
    nameController = TextEditingController(text: widget.displayName);
    usernameController = TextEditingController(text: widget.username);
    bioController = TextEditingController(text: widget.bio);
  }

  @override
  void dispose() {
    nameController.dispose();
    usernameController.dispose();
    bioController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: GCApp.surface,
    title: const Text('Edit profile'),
    content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(controller: nameController, maxLength: 40, decoration: const InputDecoration(labelText: 'Display name', counterText: '')),
      const SizedBox(height: 12),
      TextField(controller: usernameController, maxLength: 24, decoration: const InputDecoration(labelText: 'Username', prefixText: '@', counterText: '')),
      const SizedBox(height: 12),
      TextField(controller: bioController, maxLength: 120, maxLines: 3, decoration: const InputDecoration(labelText: 'Bio', alignLabelWithHint: true)),
    ])),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: () => Navigator.pop(context, _ProfileDraft(nameController.text, usernameController.text, bioController.text)), child: const Text('Save')),
    ],
  );
}

class PlaceholderPage extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;

  const PlaceholderPage({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 58,
              color: GCApp.lilac,
            ),
            const SizedBox(height: 18),
            Text(
              title,
              style: const TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              description,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white54,
                fontSize: 15,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
