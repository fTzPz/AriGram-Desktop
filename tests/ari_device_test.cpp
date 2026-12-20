#include "settings/sections/ari_device.h"
int main() {
	using namespace AriDevice;
	if (!validOrigin("https://portal.example") || validOrigin("https://user@portal.example")
		|| validOrigin("https://example.org/a") || validOrigin("http://example.org")) return 1;
	auto token = QByteArray("ag1_") + QByteArray(43,'a');
	if (!validToken(token) || validToken(token + '\n') || validToken(QByteArray(43,'a'))) return 2;
	auto obj = QJsonObject{{"account_id",123},{"plan","FREE"},{"expires_at",99},
		{"role","USER"},{"premium_until",QJsonValue::Null},{"open_tickets",0}};
	if (!validAccount(obj,123,98) || validAccount(obj,124,98) || validAccount(obj,123,99)) return 3;
	obj["plan"] = "CUSTOM";
	if (validAccount(obj,123,98)) return 4;
	obj["plan"] = "LIFETIME_PREMIUM";
	if (validAccount(obj,123,98)) return 7;
	obj["role"] = "FOUNDER";
	if (!validAccount(obj,123,98) || !describeAccount(obj,true).contains("бессрочно")
		|| !describeAccount(obj,false).contains("Device linked until")) return 8;
	obj["premium_until"] = 200;
	if (validAccount(obj,123,98)) return 9;
	obj["role"] = "USER";
	obj["plan"] = "PREMIUM";
	if (!validAccount(obj,123,98) || !describeAccount(obj,false).contains("Premium until")) return 10;
	obj["premium_until"] = 98;
	if (validAccount(obj,123,98)) return 11;
	obj["plan"] = "FREE";
	if (!validAccount(obj,123,98)) return 12;
	obj["open_tickets"] = -1;
	if (validAccount(obj,123,98)) return 13;
#ifdef Q_OS_WIN
	auto blob = protect(token,"one",true);
	if (blob.isEmpty() || protect(blob,"two",false)==token || protect(blob,"one",false)!=token) return 5;
#else
	if (!protect(token,"one",true).isEmpty()) return 6;
#endif
	return 0;
}
