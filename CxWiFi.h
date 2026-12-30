// CxWiFi.h - Wi-Fi Transfer: a small web server that takes files from a browser and puts each in its folder.
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT BOOL CxWiFiIsOn(void);
FOUNDATION_EXPORT BOOL CxWiFiSetOn(BOOL on);          // NO when the server could not start
FOUNDATION_EXPORT NSString *CxWiFiAddress(void);      // "http://192.168.1.20:8080", nil when not on a Wi-Fi network
