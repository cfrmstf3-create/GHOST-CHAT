part of 'generated.dart';

class GetMyPostsVariablesBuilder {
  
  final FirebaseDataConnect _dataConnect;
  GetMyPostsVariablesBuilder(this._dataConnect, );
  Deserializer<GetMyPostsData> dataDeserializer = (dynamic json)  => GetMyPostsData.fromJson(jsonDecode(json));
  
  Future<QueryResult<GetMyPostsData, void>> execute({QueryFetchPolicy fetchPolicy = QueryFetchPolicy.preferCache}) {
    return ref().execute(fetchPolicy: fetchPolicy);
  }

  QueryRef<GetMyPostsData, void> ref() {
    
    return _dataConnect.query("GetMyPosts", dataDeserializer, emptySerializer, null);
  }
}

@immutable
class GetMyPostsPosts {
  final String id;
  final String contentText;
  final String mediaUrl;
  final Timestamp createdAt;
  GetMyPostsPosts.fromJson(dynamic json):
  
  id = nativeFromJson<String>(json['id']),
  contentText = nativeFromJson<String>(json['contentText']),
  mediaUrl = nativeFromJson<String>(json['mediaUrl']),
  createdAt = Timestamp.fromJson(json['createdAt']);
  @override
  bool operator ==(Object other) {
    if(identical(this, other)) {
      return true;
    }
    if(other.runtimeType != runtimeType) {
      return false;
    }

    final GetMyPostsPosts otherTyped = other as GetMyPostsPosts;
    return id == otherTyped.id && 
    contentText == otherTyped.contentText && 
    mediaUrl == otherTyped.mediaUrl && 
    createdAt == otherTyped.createdAt;
    
  }
  @override
  int get hashCode => Object.hashAll([id.hashCode, contentText.hashCode, mediaUrl.hashCode, createdAt.hashCode]);
  

  Map<String, dynamic> toJson() {
    Map<String, dynamic> json = {};
    json['id'] = nativeToJson<String>(id);
    json['contentText'] = nativeToJson<String>(contentText);
    json['mediaUrl'] = nativeToJson<String>(mediaUrl);
    json['createdAt'] = createdAt.toJson();
    return json;
  }

  GetMyPostsPosts({
    required this.id,
    required this.contentText,
    required this.mediaUrl,
    required this.createdAt,
  });
}

@immutable
class GetMyPostsData {
  final List<GetMyPostsPosts> posts;
  GetMyPostsData.fromJson(dynamic json):
  
  posts = (json['posts'] as List<dynamic>)
        .map((e) => GetMyPostsPosts.fromJson(e))
        .toList();
  @override
  bool operator ==(Object other) {
    if(identical(this, other)) {
      return true;
    }
    if(other.runtimeType != runtimeType) {
      return false;
    }

    final GetMyPostsData otherTyped = other as GetMyPostsData;
    return posts == otherTyped.posts;
    
  }
  @override
  int get hashCode => posts.hashCode;
  

  Map<String, dynamic> toJson() {
    Map<String, dynamic> json = {};
    json['posts'] = posts.map((e) => e.toJson()).toList();
    return json;
  }

  GetMyPostsData({
    required this.posts,
  });
}

