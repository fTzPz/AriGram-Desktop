#include "settings/sections/ari_device.h"
int main() {
	using namespace AriDevice;
	if (!validOrigin("https://portal.example") || validOrigin("https://user@portal.example")
		|| validOrigin("https://example.org/a") || validOrigin("http://example.org")) return 1;
	auto token = QByteArray("ag1_") + QByteArray(43,'a');
	if (!validToken(token) || validToken(token + '\n') || validToken(QByteArray(43,'a'))) return 2;
	auto obj = QJsonObject{{"account_id",123},{"plan","FREE"},{"expires_at",99}};
	if (!validAccount(obj,123,98) || validAccount(obj,124,98) || validAccount(obj,123,99)) return 3;
	obj["plan"] = "CUSTOM";
	if (validAccount(obj,123,98)) return 4;
#ifdef Q_OS_WIN
	auto blob = protect(token,"one",true);
	if (blob.isEmpty() || protect(blob,"two",false)==token || protect(blob,"one",false)!=token) return 5;
#else
	if (!protect(token,"one",true).isEmpty()) return 6;
#endif
	return 0;
}
