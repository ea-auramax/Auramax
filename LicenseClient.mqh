//+------------------------------------------------------------------+
//|  LicenseClient.mqh  -  EA Auramax license verification          |
//|  Calls the ea-auramax.com platform to validate a license key.    |
//|  Uses WebRequest -> you must whitelist the host in MT5           |
//|  (Tools > Options > Expert Advisors > Allow WebRequest).         |
//+------------------------------------------------------------------+
#property strict

// The platform's verify endpoint. Change to your production domain.
#define AURAMAX_VERIFY_URL "https://api.ea-auramax.com/api/license/verify"

class CLicenseClient
{
private:
   string            m_licenseKey;
   string            m_serverUrl;
   long              m_lastCheckTick;
   int               m_verifyInterval;      // seconds between checks
   datetime          m_lastVerified;
   bool              m_isValid;
   string            m_strategyId;          // strategy params returned from server
   string            m_activeProfile;
   double            m_riskPerTrade;
   double            m_maxDailyLoss;
   double            m_maxDrawdown;
   int               m_maxPositions;
   string            m_errorMsg;

   string            URLEncode(const string s);
   string            HttpRequest(const string endpoint, const string body);

public:
                     CLicenseClient();
   void              Init(const string key, const string serverUrl, const int intervalSec);
   bool              Verify();                       // returns true if license active
   bool              IsValid() const { return m_isValid; }
   void              OnTickCheck();                  // throttled re-check
   string            GetError() const { return m_errorMsg; }
   string            StrategyId() const { return m_strategyId; }
   string            ActiveProfile() const { return m_activeProfile; }
   double            RiskPerTrade() const { return m_riskPerTrade; }
   double            MaxDailyLoss() const { return m_maxDailyLoss; }
   double            MaxDrawdown() const { return m_maxDrawdown; }
   int               MaxPositions() const { return m_maxPositions; }
};

CLicenseClient::CLicenseClient()
{
   m_isValid = false;
   m_lastCheckTick = 0;
   m_verifyInterval = 3600;
   m_riskPerTrade = 1.0;
   m_maxDailyLoss = 3.0;
   m_maxDrawdown = 10.0;
   m_maxPositions = 1;
   m_errorMsg = "";
}

void CLicenseClient::Init(const string key, const string serverUrl, const int intervalSec)
{
   m_licenseKey = key;
   if(StringLen(serverUrl) > 0)
      m_serverUrl = serverUrl;
   else
      m_serverUrl = AURAMAX_VERIFY_URL;
   m_verifyInterval = (intervalSec > 30) ? intervalSec : 3600;
   m_isValid = false;
   m_lastCheckTick = 0;
}

string CLicenseClient::URLEncode(const string s)
{
   string out = "";
   int len = StringLen(s);
   for(int i = 0; i < len; i++)
   {
      uchar c = StringGetCharacter(s, i);
      if((c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z')
         || c == '-' || c == '_' || c == '.')
         out += ShortToString(c);
      else
         out += StringFormat("%%%02X", c);
   }
   return out;
}

string CLicenseClient::HttpRequest(const string endpoint, const string body)
{
   // Build the request with the POST payload (URL-encoded form).
   char postData[];
   int len = StringToCharArray(body, postData, 0, StringLen(body), CP_UTF8);
   ArrayResize(postData, len);

   char headers[];
   string headersStr = "Content-Type: application/x-www-form-urlencoded\r\n";
   StringToCharArray(headersStr, headers, 0, StringLen(headersStr));

   char result[];
   string resultHeaders;
   int timeout = 5000;
   int code = WebRequest("POST", endpoint, "", timeout, headers, postData, result, resultHeaders);

   if(code == -1)
   {
      int err = GetLastError();
      // 4014 -> the URL is not whitelisted in MT5 settings.
      if(err == 4014)
         m_errorMsg = "WebRequest blocked: whitelist " + endpoint + " in MT5 Tools>Options>Expert Advisors>Allow WebRequest.";
      else
         m_errorMsg = "WebRequest error " + IntegerToString(err);
      return "";
   }
   if(code < 200 || code >= 300)
   {
      m_errorMsg = "Server responded HTTP " + IntegerToString(code);
      return "";
   }
   return CharArrayToString(result, 0, WHOLE_ARRAY, CP_UTF8);
}

// Parses JSON. We keep it minimal and only extract the fields we need to avoid
// pulling in a full JSON library. Server response:
// {"valid":true,"strategyId":"...","profile":"SCALP","riskPerTrade":1.0,
//  "maxDailyLoss":3.0,"maxDrawdown":10.0,"maxPositions":1,"expiresAt":"..."}
bool CLicenseClient::Verify()
{
   m_errorMsg = "";
   string body = StringFormat("licenseKey=%s", URLEncode(m_licenseKey));
   string resp = HttpRequest(m_serverUrl, body);
   if(StringLen(resp) == 0)
   {
      // Network/whitelist failure: keep last known state, do NOT brick the EA
      // on a transient outage, but only when we were previously valid.
      if(m_isValid)
         m_lastVerified = TimeCurrent();
      return m_isValid;
   }

   string validStr = GetTokenString(resp, "\"valid\":");
   bool valid = (StringFind(validStr, "true") >= 0);

   m_strategyId = GetTokenString(resp, "\"strategyId\":");
   m_activeProfile = GetTokenString(resp, "\"profile\":");
   m_riskPerTrade   = GetTokenDouble(resp, "\"riskPerTrade\":");
   m_maxDailyLoss   = GetTokenDouble(resp, "\"maxDailyLoss\":");
   m_maxDrawdown    = GetTokenDouble(resp, "\"maxDrawdown\":");
   m_maxPositions   = (int)GetTokenDouble(resp, "\"maxPositions\":");

   m_isValid = valid;
   m_lastVerified = TimeCurrent();
   if(!valid)
      m_errorMsg = "License is invalid or expired.";
   return m_isValid;
}

void CLicenseClient::OnTickCheck()
{
   long elapsed = GetTickCount64() - m_lastCheckTick;
   if(elapsed < (long)m_verifyInterval * 1000)
      return;
   m_lastCheckTick = GetTickCount64();
   Verify();
}

// Minimal JSON string-value extractor: finds "key": and returns the value
// up to the next comma or closing brace, quotes stripped.
string CLicenseClient::GetTokenString(const string json, const string key)
{
   int pos = StringFind(json, key);
   if(pos < 0)
      return "";
   pos += StringLen(key);
   if(pos >= StringLen(json))
      return "";
   // skip whitespace and opening quote
   while(pos < StringLen(json) && (json[pos] == ' ' || json[pos] == '\t')) pos++;
   if(pos < StringLen(json) && json[pos] == '"')
      pos++;
   string val = "";
   while(pos < StringLen(json))
   {
      ushort c = StringGetCharacter(json, pos);
      if(c == '"' || c == ',' || c == '}')
         break;
      val += ShortToString(c);
      pos++;
   }
   return val;
}

double CLicenseClient::GetTokenDouble(const string json, const string key)
{
   return StringToDouble(GetTokenString(json, key));
}
