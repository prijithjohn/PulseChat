import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/call_repository.dart';
import '../../domain/models/call_log_entry.dart';

final callRepositoryProvider = Provider<CallRepository>((ref) {
  return CallRepository();
});

class CallHistoryState {
  final List<CallLogEntry> entries;
  final bool isLoading;
  final String? errorMessage;

  const CallHistoryState({
    this.entries = const [],
    this.isLoading = false,
    this.errorMessage,
  });

  CallHistoryState copyWith({
    List<CallLogEntry>? entries,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
  }) {
    return CallHistoryState(
      entries: entries ?? this.entries,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class CallHistoryNotifier extends Notifier<CallHistoryState> {
  late final CallRepository _repository;

  @override
  CallHistoryState build() {
    _repository = ref.read(callRepositoryProvider);
    return const CallHistoryState();
  }

  Future<void> load() async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final entries = await _repository.listCallHistory();
      state = state.copyWith(
        entries: entries,
        isLoading: false,
        clearError: true,
      );
    } on DioException catch (e) {
      final msg = e.response?.data is Map && e.response?.data['detail'] != null
          ? e.response?.data['detail'].toString()
          : 'Failed to load call history.';
      state = state.copyWith(isLoading: false, errorMessage: msg);
    } catch (_) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'An unexpected error occurred.',
      );
    }
  }
}

final callHistoryProvider =
    NotifierProvider<CallHistoryNotifier, CallHistoryState>(
      CallHistoryNotifier.new,
    );
