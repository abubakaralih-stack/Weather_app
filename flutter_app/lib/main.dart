import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:flutter/foundation.dart'; // Para sa kIsWeb helper
import 'package:flutter_markdown/flutter_markdown.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext WidgetContext) {
    return MaterialApp(
      title: 'AI Mobile Weather',
      theme: ThemeData(
        brightness: Brightness.dark,
        primarySwatch: Colors.blue,
        scaffoldBackgroundColor: const Color(0xFF121214),
        cardTheme: const CardThemeData(color: Color(0xFF1E1E24)),
      ),
      home: const WeatherHomeScreen(),
    );
  }
}

// --- Data Structure Model ---
class WeatherData {
  final String cityName;
  final String country;
  final double temperature;
  final double feelsLike;
  final int humidity;
  final double windSpeed;
  final String condition;
  final String description;
  final String iconCode;
  final String aiInsight;

  WeatherData({
    required this.cityName,
    required this.country,
    required this.temperature,
    required this.feelsLike,
    required this.humidity,
    required this.windSpeed,
    required this.condition,
    required this.description,
    required this.iconCode,
    required this.aiInsight,
  });

  factory WeatherData.fromJson(Map<String, dynamic> json) {
    return WeatherData(
      cityName: json['cityName'] ?? '',
      country: json['country'] ?? '',
      temperature: (json['temperature'] as num).toDouble(),
      feelsLike: (json['feelsLike'] as num).toDouble(),
      humidity: json['humidity'] ?? 0,
      windSpeed: (json['windSpeed'] as num).toDouble(),
      condition: json['condition'] ?? '',
      description: json['description'] ?? '',
      iconCode: json['iconCode'] ?? '01d',
      aiInsight: json['aiInsight'] ?? '',
    );
  }
}

// --- UI Display Screen ---
class WeatherHomeScreen extends StatefulWidget {
  const WeatherHomeScreen({Key? key}) : super(key: key);

  @override
  _WeatherHomeScreenState createState() => _WeatherHomeScreenState();
}

class _WeatherHomeScreenState extends State<WeatherHomeScreen> {
  final TextEditingController _searchController = TextEditingController();
  final String userId = "mobile_user_1"; // Mock static user profile reference
  
  WeatherData? _weather;
  List<String> _favorites = [];
  bool _isLoading = false;
  String _errorMessage = '';

  // Network Fallback Resolution Helper
  String get backendBaseUrl {
    if (kIsWeb) {
      return "http://127.0.0.1:8000/api"; // Siguradong IP address para sa Chrome Web sa Linux
    }
    return "http://10.0.2.2:8000/api"; // Para sa mobile emulators kung sakali
  }

  @override
  void initState() {
    super.initState();
    _fetchFavorites();
    _fetchWeatherData("Manila"); // Default lookup initialization load
  }

  // FIXED: Pinatibay ang search functionality at nililinis ang state para sa bagong lungsod
  Future<void> _fetchWeatherData(String targetCity) async {
    final cleanCity = targetCity.trim();
    if (cleanCity.isEmpty) return;

    setState(() {
      _isLoading = true;
      _errorMessage = '';
      _weather = null; // I-clear ang lumang data para mag-trigger ng loading at fresh rebuild
    });

    try {
      final response = await http.get(
        Uri.parse('$backendBaseUrl/weather?city=${Uri.encodeComponent(cleanCity)}'),
      ).timeout(const Duration(seconds: 15)); // Nagdagdag ng timeout para hindi ma-hang

      if (response.statusCode == 200) {
        setState(() {
          _weather = WeatherData.fromJson(jsonDecode(response.body));
          _isLoading = false;
        });
      } else {
        final errorBody = jsonDecode(response.body);
        setState(() {
          _errorMessage = errorBody['detail'] ?? 'An error occurred serving data layers.';
          _isLoading = false;
        });
      }
    } catch (e) {
      setState(() {
        _errorMessage = "Cannot connect to your backend API server. Verify it is running locally.";
        _isLoading = false;
      });
    }
  }

  Future<void> _fetchFavorites() async {
    try {
      final response = await http.get(Uri.parse('$backendBaseUrl/favorites/$userId'));
      if (response.statusCode == 200) {
        final List<dynamic> data = jsonDecode(response.body);
        setState(() {
          _favorites = data.cast<String>();
        });
      }
    } catch (_) {}
  }

  Future<void> _toggleFavorite(String targetCity) async {
    final cleanCity = targetCity.trim().toLowerCase();
    final standsAsFavorite = _favorites.contains(cleanCity);

    try {
      if (standsAsFavorite) {
        final response = await http.delete(
          Uri.parse('$backendBaseUrl/favorites'),
          headers: {"Content-Type": "application/json"},
          body: jsonEncode({"userId": userId, "city": cleanCity}),
        );
        if (response.statusCode == 200) {
          setState(() { _favorites.remove(cleanCity); });
        }
      } else {
        final response = await http.post(
          Uri.parse('$backendBaseUrl/favorites'),
          headers: {"Content-Type": "application/json"},
          body: jsonEncode({"userId": userId, "city": cleanCity}),
        );
        if (response.statusCode == 200) {
          setState(() { _favorites.add(cleanCity); });
        }
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final isFav = _weather != null && _favorites.contains(_weather!.cityName.toLowerCase());

    return Scaffold(
      appBar: AppBar(
        title: const Text('💡 WeatherAI Mobile'),
        elevation: 0,
        backgroundColor: Colors.transparent,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Search Input Row
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    decoration: InputDecoration(
                      hintText: 'Enter city name...',
                      filled: true,
                      fillColor: const Color(0xFF1E1E24),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onSubmitted: (value) => _fetchWeatherData(value), // Pwede ring mag-search gamit ang Enter key
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: () {
                    // Kinukuha ang pinakabagong text mula sa controller kapag pinindot ang button
                    _fetchWeatherData(_searchController.text);
                  },
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.all(16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Icon(Icons.search),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Async State Switches
            if (_isLoading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 40.0),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (_errorMessage.isNotEmpty)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: Colors.redAccent.withOpacity(0.1), borderRadius: BorderRadius.circular(12)),
                child: Text(_errorMessage, style: const TextStyle(color: Colors.redAccent)),
              )
            else if (_weather != null) ...[
              // Primary Weather Core Card Layout
              Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Padding(
                  padding: const EdgeInsets.all(20.0),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${_weather!.cityName}, ${_weather!.country}', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 4),
                              Text(_weather!.description, style: const TextStyle(fontSize: 16, color: Colors.grey)),
                            ],
                          ),
                          IconButton(
                            icon: Icon(isFav ? Icons.favorite : Icons.favorite_border, color: isFav ? Colors.red : Colors.white),
                            onPressed: () => _toggleFavorite(_weather!.cityName),
                          )
                        ],
                      ),
                      const SizedBox(height: 24),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('${_weather!.temperature.toStringAsFixed(1)}°C', style: const TextStyle(fontSize: 48, fontWeight: FontWeight.w300)),
                          Image.network(
                            'https://openweathermap.org/img/wn/${_weather!.iconCode}@2x.png',
                            errorBuilder: (ctx, err, stack) => const Icon(Icons.wb_cloudy, size: 48),
                          ),
                        ],
                      ),
                      const Divider(height: 32, color: Colors.white10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          _buildMetric(Icons.thermostat, '${_weather!.feelsLike.toStringAsFixed(1)}°C', 'Feels Like'),
                          _buildMetric(Icons.water_drop, '${_weather!.humidity}%', 'Humidity'),
                          _buildMetric(Icons.air, '${_weather!.windSpeed} m/s', 'Wind'),
                        ],
                      )
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // AI Insights Native Markdown Card
              Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Padding(
                  padding: const EdgeInsets.all(20.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.auto_awesome, color: Colors.amberAccent, size: 20),
                          SizedBox(width: 8),
                          Text('GROQ AI MOBILE INSIGHT', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.amberAccent)),
                        ],
                      ),
                      const SizedBox(height: 12),
                      MarkdownBody(
                        data: _weather!.aiInsight,
                        styleSheet: MarkdownStyleSheet(
                          p: const TextStyle(fontSize: 15, height: 1.4, color: Color(0xFFE2E2E6)),
                          h2: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            ]
          ],
        ),
      ),
    );
  }

  Widget _buildMetric(IconData icon, String val, String name) {
    return Column(
      children: [
        Icon(icon, size: 20, color: Colors.blueAccent),
        const SizedBox(height: 4),
        Text(val, style: const TextStyle(fontWeight: FontWeight.bold)),
        Text(name, style: const TextStyle(fontSize: 12, color: Colors.grey)),
      ],
    );
  }
}