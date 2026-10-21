import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/features/favourites/presentation/providers/favourites_provider.dart';

import '../../support/fake_favourite_repository.dart';

void main() {
  ProviderContainer createContainer(FakeFavouriteRepository repository) {
    final container = ProviderContainer(
      overrides: [favouriteRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('loads favourites once and exposes hasLoaded', () async {
    final repository = FakeFavouriteRepository(
      initial: [
        buildFavourite(userId: 'user-1', name: 'Alice'),
        buildFavourite(userId: 'user-2', name: 'Bob'),
      ],
    );
    final container = createContainer(repository);
    final notifier = container.read(favouritesProvider.notifier);

    await notifier.loadFavourites();
    var state = container.read(favouritesProvider);
    expect(state.hasLoaded, isTrue);
    expect(state.favourites.map((item) => item.favouriteUserId), [
      'user-1',
      'user-2',
    ]);
    expect(repository.listCalls, 1);

    await notifier.loadFavourites();
    expect(repository.listCalls, 1);

    await notifier.loadFavourites(force: true);
    expect(repository.listCalls, 2);
  });

  test('load failure keeps hasLoaded false and can be retried', () async {
    final repository = FakeFavouriteRepository();
    repository.listError = 'Favourites are unavailable.';
    final container = createContainer(repository);
    final notifier = container.read(favouritesProvider.notifier);

    await notifier.loadFavourites();
    var state = container.read(favouritesProvider);
    expect(state.isLoading, isFalse);
    expect(state.hasLoaded, isFalse);
    expect(state.errorMessage, 'Favourites are unavailable.');

    repository.listError = null;
    await notifier.loadFavourites();
    state = container.read(favouritesProvider);
    expect(state.hasLoaded, isTrue);
    expect(state.errorMessage, isNull);
  });

  test(
    'adding is deduplicated, sorted, and updates the existing row',
    () async {
      final repository = FakeFavouriteRepository();
      repository.buildContact = (userId) => buildFavourite(
        userId: userId,
        name: userId == 'user-2' ? 'Zara' : 'Alice',
      );
      final container = createContainer(repository);
      final notifier = container.read(favouritesProvider.notifier);

      expect(await notifier.addFavourite('user-2'), isNull);
      expect(await notifier.addFavourite('user-1'), isNull);
      expect(await notifier.addFavourite('user-2'), isNull);

      final state = container.read(favouritesProvider);
      expect(state.favourites.map((item) => item.favouriteUserId), [
        'user-1',
        'user-2',
      ]);
      expect(repository.addCalls, ['user-2', 'user-1', 'user-2']);
    },
  );

  test(
    'add failure returns the backend message and leaves state unchanged',
    () async {
      final repository = FakeFavouriteRepository();
      repository.addError = 'Cannot favourite a blocked user.';
      final container = createContainer(repository);
      final notifier = container.read(favouritesProvider.notifier);

      final error = await notifier.addFavourite('user-1');

      expect(error, 'Cannot favourite a blocked user.');
      expect(container.read(favouritesProvider).favourites, isEmpty);
      expect(container.read(favouritesProvider).isBusy('user-1'), isFalse);
    },
  );

  test('duplicate taps are ignored while an add is in flight', () async {
    final repository = FakeFavouriteRepository();
    repository.addCompleter = Completer();
    final container = createContainer(repository);
    final notifier = container.read(favouritesProvider.notifier);

    final first = notifier.addFavourite('user-1');
    expect(container.read(favouritesProvider).isBusy('user-1'), isTrue);
    final second = await notifier.addFavourite('user-1');

    expect(second, isNull);
    expect(repository.addCalls, ['user-1']);

    repository.addCompleter!.complete(
      buildFavourite(userId: 'user-1', name: 'Alice'),
    );
    await first;

    final state = container.read(favouritesProvider);
    expect(state.isBusy('user-1'), isFalse);
    expect(state.isFavourite('user-1'), isTrue);
    expect(state.favourites, hasLength(1));
  });

  test('remove updates the list and is idempotent', () async {
    final repository = FakeFavouriteRepository(
      initial: [buildFavourite(userId: 'user-1')],
    );
    final container = createContainer(repository);
    final notifier = container.read(favouritesProvider.notifier);
    await notifier.loadFavourites();

    expect(await notifier.removeFavourite('user-1'), isNull);
    expect(container.read(favouritesProvider).favourites, isEmpty);

    expect(await notifier.removeFavourite('user-1'), isNull);
    expect(repository.removeCalls, ['user-1', 'user-1']);
  });

  test(
    'remove failure returns the backend message and keeps the row',
    () async {
      final repository = FakeFavouriteRepository(
        initial: [buildFavourite(userId: 'user-1')],
      );
      repository.removeError = 'Could not remove favourite.';
      final container = createContainer(repository);
      final notifier = container.read(favouritesProvider.notifier);
      await notifier.loadFavourites();

      final error = await notifier.removeFavourite('user-1');

      expect(error, 'Could not remove favourite.');
      expect(container.read(favouritesProvider).isFavourite('user-1'), isTrue);
      expect(container.read(favouritesProvider).isBusy('user-1'), isFalse);
    },
  );

  test('clear discards account-scoped state', () async {
    final repository = FakeFavouriteRepository(
      initial: [buildFavourite(userId: 'user-1')],
    );
    final container = createContainer(repository);
    final notifier = container.read(favouritesProvider.notifier);
    await notifier.loadFavourites();

    notifier.clear();

    final state = container.read(favouritesProvider);
    expect(state.favourites, isEmpty);
    expect(state.hasLoaded, isFalse);
    expect(state.errorMessage, isNull);
  });

  test('an old load cannot repopulate state after clear', () async {
    final repository = FakeFavouriteRepository();
    repository.listCompleter = Completer();
    final container = createContainer(repository);
    final notifier = container.read(favouritesProvider.notifier);

    final load = notifier.loadFavourites();
    expect(container.read(favouritesProvider).isLoading, isTrue);
    notifier.clear();
    repository.listCompleter!.complete([buildFavourite(userId: 'old-account')]);
    await load;

    final state = container.read(favouritesProvider);
    expect(state.favourites, isEmpty);
    expect(state.hasLoaded, isFalse);
    expect(state.isLoading, isFalse);
  });

  test('an old add cannot repopulate state after clear', () async {
    final repository = FakeFavouriteRepository();
    repository.addCompleter = Completer();
    final container = createContainer(repository);
    final notifier = container.read(favouritesProvider.notifier);

    final add = notifier.addFavourite('old-account');
    expect(container.read(favouritesProvider).isBusy('old-account'), isTrue);
    notifier.clear();
    repository.addCompleter!.complete(buildFavourite(userId: 'old-account'));
    await add;

    final state = container.read(favouritesProvider);
    expect(state.favourites, isEmpty);
    expect(state.busyUserIds, isEmpty);
  });
}
