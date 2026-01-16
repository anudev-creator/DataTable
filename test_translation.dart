import 'package:translator/translator.dart';

void main() async {
  final translator = GoogleTranslator();
  try {
    var names = ["Rajeevan", "rajeevan", "Name is Rajeevan", "Mr. Rajeevan"];
    for (var name in names) {
      var translation = await translator.translate(name, from: 'en', to: 'ml');
      print("$name -> ${translation.text} (Source: ${translation.source})");
      await Future.delayed(Duration(milliseconds: 500));
    }
  } catch (e) {
    print("Error: $e");
  }
}
