import 'package:bluefish/services/mention/mention_service.dart';
import 'package:flutter/material.dart';

abstract class MentionViewModel<T> extends ChangeNotifier {
  final MentionService<T> _service;
  final Map<String, String> Function()? _queryParametersProvider;

  MentionViewModel(
    this._service, {
    Map<String, String> Function()? queryParametersProvider,
  }) : _queryParametersProvider = queryParametersProvider;

  String? pageStr;
  bool hasNextPage = false;
  int _successfulRequestCount = 0;
  bool _isLoading = false;
  bool get isLoading => _isLoading;
  int get successfulRequestCount => _successfulRequestCount;

  List<T> _newList = [];
  List<T> get newList => _newList;

  List<T> _oldList = [];
  List<T> get oldList => _oldList;

  Future<void> init() async {
    if (_isLoading) return;
    _isLoading = true;
    notifyListeners();
    try {
      final (
        newList: newItems,
        oldList: oldItems,
        :pageStr,
        :hasNextPage,
      ) = await _service.getList(
        queryParameters: _queryParametersProvider?.call() ?? const {},
      );
      _newList = newItems;
      _oldList = oldItems;
      this.pageStr = pageStr;
      this.hasNextPage = hasNextPage;
      _successfulRequestCount += 1;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> loadMore() async {
    if (_isLoading || !hasNextPage) return;
    _isLoading = true;
    notifyListeners();
    if (pageStr != null) {
      try {
        final (
          newList: newItems,
          oldList: oldItems,
          :pageStr,
          :hasNextPage,
        ) = await _service.getList(
          currentPageStr: this.pageStr,
          queryParameters: _queryParametersProvider?.call() ?? const {},
        );
        this.pageStr = pageStr;
        this.hasNextPage = hasNextPage;
        if (newItems.isNotEmpty) {
          _newList.addAll(newItems);
        }
        _oldList.addAll(oldItems);
        _successfulRequestCount += 1;
      } finally {
        _isLoading = false;
        notifyListeners();
      }
    }
  }
}
