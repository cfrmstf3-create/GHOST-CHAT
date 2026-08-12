part of 'generated.dart';

class CreatePostVariablesBuilder {
  String contentText;
  String mediaUrl;

  final FirebaseDataConnect _dataConnect;
  CreatePostVariablesBuilder(this._dataConnect, {required  this.contentText,required  this.mediaUrl,});
  Deserializer<CreatePostData> dataDeserializer = (dynamic json)  => CreatePostData.fromJson(jsonDecode(json));
  Serializer<CreatePostVariables> varsSerializer = (CreatePostVariables vars) => jsonEncode(vars.toJson());
  Future<OperationResult<CreatePostData, CreatePostVariables>> execute() {
    return ref().execute();
  }

  MutationRef<CreatePostData, CreatePostVariables> ref() {
    CreatePostVariables vars= CreatePostVariables(contentText: contentText,mediaUrl: mediaUrl,);
    return _dataConnect.mutation("CreatePost", dataDeserializer, varsSerializer, vars);
  }
}

@immutable
class CreatePostPostInsert {
  final String id;
  CreatePostPostInsert.fromJson(dynamic json):
  
  id = nativeFromJson<String>(json['id']);
  @override
  bool operator ==(Object other) {
    if(identical(this, other)) {
      return true;
    }
    if(other.runtimeType != runtimeType) {
      return false;
    }

    final CreatePostPostInsert otherTyped = other as CreatePostPostInsert;
    return id == otherTyped.id;
    
  }
  @override
  int get hashCode => id.hashCode;
  

  Map<String, dynamic> toJson() {
    Map<String, dynamic> json = {};
    json['id'] = nativeToJson<String>(id);
    return json;
  }

  CreatePostPostInsert({
    required this.id,
  });
}

@immutable
class CreatePostData {
  final CreatePostPostInsert post_insert;
  CreatePostData.fromJson(dynamic json):
  
  post_insert = CreatePostPostInsert.fromJson(json['post_insert']);
  @override
  bool operator ==(Object other) {
    if(identical(this, other)) {
      return true;
    }
    if(other.runtimeType != runtimeType) {
      return false;
    }

    final CreatePostData otherTyped = other as CreatePostData;
    return post_insert == otherTyped.post_insert;
    
  }
  @override
  int get hashCode => post_insert.hashCode;
  

  Map<String, dynamic> toJson() {
    Map<String, dynamic> json = {};
    json['post_insert'] = post_insert.toJson();
    return json;
  }

  CreatePostData({
    required this.post_insert,
  });
}

@immutable
class CreatePostVariables {
  final String contentText;
  final String mediaUrl;
  @Deprecated('fromJson is deprecated for Variable classes as they are no longer required for deserialization.')
  CreatePostVariables.fromJson(Map<String, dynamic> json):
  
  contentText = nativeFromJson<String>(json['contentText']),
  mediaUrl = nativeFromJson<String>(json['mediaUrl']);
  @override
  bool operator ==(Object other) {
    if(identical(this, other)) {
      return true;
    }
    if(other.runtimeType != runtimeType) {
      return false;
    }

    final CreatePostVariables otherTyped = other as CreatePostVariables;
    return contentText == otherTyped.contentText && 
    mediaUrl == otherTyped.mediaUrl;
    
  }
  @override
  int get hashCode => Object.hashAll([contentText.hashCode, mediaUrl.hashCode]);
  

  Map<String, dynamic> toJson() {
    Map<String, dynamic> json = {};
    json['contentText'] = nativeToJson<String>(contentText);
    json['mediaUrl'] = nativeToJson<String>(mediaUrl);
    return json;
  }

  CreatePostVariables({
    required this.contentText,
    required this.mediaUrl,
  });
}

