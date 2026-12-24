#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Apple's Unified Asset Framework is private; everything here is looked up at
// run time and fails closed when a class or selector is missing.
BOOL UAFLoad(void);
NSString *_Nullable UAFAssetType(NSString *assetSet);
// Bytes the asset service reports on disk for a set, or -1 when unknown.
int64_t UAFDownloadedBytes(NSString *assetSet, NSError *_Nullable *_Nullable error);
// The asset service's own inventory of installed assets, with their sizes.
// Returns nil if the interface is missing, the call fails, or the response
// cannot be decoded as a dictionary.
NSDictionary *_Nullable UAFInformation(NSError *_Nullable *_Nullable error);
// Asks the asset service to remove the downloaded models of these sets.
// An empty list is refused: the service reads a missing list as "every set".
// When the asset service refuses the connection, as macOS 27.3 does for apps
// Apple didn't sign, the request goes through siriknowledged instead.
void UAFResetAssetSets(NSArray<NSString *> *assetSets,
                       void (^completion)(NSError *_Nullable error));
// Whether an error means the asset service refused or dropped the connection.
BOOL UAFRefusedConnection(NSError *_Nullable error);

NS_ASSUME_NONNULL_END
