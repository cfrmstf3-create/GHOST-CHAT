library dataconnect_generated;
import 'package:firebase_data_connect/firebase_data_connect.dart';
import 'package:flutter/foundation.dart';
import 'dart:convert';

part 'create_post.dart';

part 'get_my_posts.dart';







class DefaultConnector {
  
  
  CreatePostVariablesBuilder createPost ({required String contentText, required String mediaUrl, }) {
    return CreatePostVariablesBuilder(dataConnect, contentText: contentText,mediaUrl: mediaUrl,);
  }
  
  
  GetMyPostsVariablesBuilder getMyPosts () {
    return GetMyPostsVariablesBuilder(dataConnect, );
  }
  

  static ConnectorConfig connectorConfig = ConnectorConfig(
    'us-east4',
    'default',
    'ghost-chat-ae9f9-service',
  );

  DefaultConnector({required this.dataConnect});
  static DefaultConnector get instance {
    
    CacheSettings cacheSettings = CacheSettings(
      maxAge: Duration(milliseconds:0),
      storage: CacheStorage.persistent,
    );
    
    return DefaultConnector(
        dataConnect: FirebaseDataConnect.instanceFor(
            connectorConfig: connectorConfig,
            
            cacheSettings: cacheSettings,
            
            sdkType: CallerSDKType.generated));
  }

  FirebaseDataConnect dataConnect;
}
