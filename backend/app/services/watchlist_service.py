from fastapi import HTTPException, status
from supabase import Client

from app.models.watchlist import AddWatchlistRequest, WatchlistItemResponse
from app.services.asset_catalog import LISTED_STATUSES, get_asset
from app.services.quote_service import Quote, get_quote, get_quotes
from app.services.topic_service import auto_subscribe, auto_unsubscribe


def _build_response(row: dict, quote: Quote) -> WatchlistItemResponse:
    return WatchlistItemResponse(
        id=row['id'],
        user_id=row['user_id'],
        asset_symbol=row['asset_symbol'],
        asset_type=row['asset_type'],
        current_price=quote.price,
        price_change=quote.change,
        price_change_pct=quote.change_pct,
        added_at=str(row['added_at']),
    )


def get_watchlist(db: Client, user_id: str) -> list[WatchlistItemResponse]:
    result = db.table('watchlist').select('*').eq('user_id', user_id).execute()
    quotes = get_quotes({row['asset_symbol']: row['asset_type'] for row in result.data})
    return [_build_response(row, quotes[row['asset_symbol']]) for row in result.data]


def add_item(db: Client, user_id: str, request: AddWatchlistRequest) -> WatchlistItemResponse:
    asset = get_asset(db, request.asset_symbol)
    if asset is None or asset['status'] not in LISTED_STATUSES:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail='Unknown asset symbol',
        )
    symbol = asset['symbol']

    existing = (
        db.table('watchlist')
        .select('id')
        .eq('user_id', user_id)
        .eq('asset_symbol', symbol)
        .execute()
    )
    if existing.data:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail='Asset already in watchlist',
        )

    result = db.table('watchlist').insert({
        'user_id': user_id,
        'asset_symbol': symbol,
        'asset_type': asset['type'],
        'category': asset['category'],
    }).execute()

    if not result.data:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail='Failed to add to watchlist',
        )

    auto_subscribe(db, user_id, asset['category'])
    return _build_response(result.data[0], get_quote(symbol, asset['type']))


def delete_item(db: Client, user_id: str, item_id: str) -> None:
    ownership = (
        db.table('watchlist')
        .select('id, category')
        .eq('id', item_id)
        .eq('user_id', user_id)
        .execute()
    )
    if not ownership.data:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail='Item not found',
        )

    category = ownership.data[0].get('category')
    db.table('watchlist').delete().eq('id', item_id).execute()
    auto_unsubscribe(db, user_id, category)
