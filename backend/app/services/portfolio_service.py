import logging
from datetime import date, timedelta

from fastapi import HTTPException, status
from supabase import Client

from app.models.portfolio import AddAssetRequest, AssetResponse, PortfolioResponse, UpdateAssetRequest
from app.services.asset_catalog import LISTED_STATUSES, get_asset
from app.services.currency_service import rate_on
from app.services.price_history_service import read_closes
from app.services.quote_service import Quote, get_quote, get_quotes
from app.services.topic_service import auto_subscribe, auto_unsubscribe

logger = logging.getLogger(__name__)


def _response(row: dict, quote: Quote) -> AssetResponse:
    price = quote.price
    return AssetResponse(
        id=row['id'],
        user_id=row['user_id'],
        asset_symbol=row['asset_symbol'],
        asset_type=row['asset_type'],
        quantity=row['quantity'],
        purchase_price=row['purchase_price'],
        current_price=price,
        current_value=price * row['quantity'] if price is not None else None,
        daily_change=round(quote.change, 4) if quote.change is not None else None,
        daily_change_pct=round(quote.change_pct, 2) if quote.change_pct is not None else None,
        added_at=str(row['added_at']),
    )


def get_portfolio(db: Client, user_id: str) -> PortfolioResponse:
    result = db.table('portfolio').select('*').eq('user_id', user_id).execute()
    quotes = get_quotes({row['asset_symbol']: row['asset_type'] for row in result.data})

    assets = []
    total_value = 0.0
    total_cost = 0.0
    total_daily_change = 0.0
    total_prev_value = 0.0

    for row in result.data:
        asset = _response(row, quotes[row['asset_symbol']])
        assets.append(asset)
        # Without a price, neither side counts; the cost alone would read as a loss.
        if asset.current_value is not None:
            total_cost += row['purchase_price'] * row['quantity']
            total_value += asset.current_value
        if asset.daily_change is not None:
            total_daily_change += asset.daily_change * row['quantity']
            total_prev_value += (asset.current_price - asset.daily_change) * row['quantity']

    total_pnl = total_value - total_cost
    total_pnl_pct = (total_pnl / total_cost * 100) if total_cost > 0 else 0.0
    total_daily_change_pct = (total_daily_change / total_prev_value * 100) if total_prev_value > 0 else 0.0

    return PortfolioResponse(
        assets=assets,
        total_value=total_value,
        total_pnl=round(total_pnl, 2),
        total_pnl_pct=round(total_pnl_pct, 2),
        total_daily_change=round(total_daily_change, 2),
        total_daily_change_pct=round(total_daily_change_pct, 2),
    )


def get_portfolio_history(db: Client, user_id: str, days: int) -> dict:
    """The user's portfolio value at each close of the last ``days`` days, from the
    shared asset_closes table, with no request to Yahoo. Like the weekly report it
    values today's holdings: a purchase within the period shows as if it had been
    held from the start. Days where a holding has no price yet are left out, so
    the line never jumps when an asset's history begins."""
    holdings = db.table("portfolio").select("asset_symbol, quantity").eq("user_id", user_id).execute().data
    quantities = {row["asset_symbol"]: float(row["quantity"]) for row in holdings}
    if not quantities:
        return {"points": []}

    start = date.today() - timedelta(days=days)
    # A week earlier as well, so every holding has a close to carry into the first day.
    rows = read_closes(db, list(quantities), (start - timedelta(days=7)).isoformat())

    by_day: dict[str, dict[str, float]] = {}
    for row in rows:
        by_day.setdefault(row["close_date"], {})[row["symbol"]] = float(row["price"])

    latest: dict[str, float] = {}
    points = []
    for day in sorted(by_day):
        latest.update(by_day[day])
        if day < start.isoformat() or len(latest) < len(quantities):
            continue
        points.append({"day": day, "value": round(sum(q * latest[s] for s, q in quantities.items()), 2)})
    return {"points": points}


def _dollar_price(request: AddAssetRequest) -> float:
    """The price paid in dollars, at the rate of the purchase day."""
    if request.currency == 'USD':
        return request.purchase_price
    try:
        rate = rate_on(request.currency, request.purchase_date)
    except Exception as e:
        logger.warning('Could not fetch the %s rate: %s', request.currency, e)
        rate = None
    if rate is None:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=f'No exchange rate for {request.currency} on that day. Try again later or enter another date.',
        )
    return request.purchase_price * rate


def add_asset(db: Client, user_id: str, request: AddAssetRequest) -> AssetResponse:
    """Add a holding. A second purchase of an asset already held joins that holding
    at the average cost of both, as a broker shows it, instead of being refused."""
    asset = get_asset(db, request.asset_symbol)
    if asset is None or asset['status'] not in LISTED_STATUSES:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail='Unknown asset symbol',
        )
    symbol = asset['symbol']
    price = _dollar_price(request)

    existing = (
        db.table('portfolio')
        .select('*')
        .eq('user_id', user_id)
        .eq('asset_symbol', symbol)
        .execute()
    )
    if existing.data:
        held = existing.data[0]
        quantity = held['quantity'] + request.quantity
        average = (held['quantity'] * held['purchase_price'] + request.quantity * price) / quantity
        result = db.table('portfolio').update({
            'quantity': quantity,
            'purchase_price': average,
        }).eq('id', held['id']).execute()
    else:
        result = db.table('portfolio').insert({
            'user_id': user_id,
            'asset_symbol': symbol,
            'asset_type': asset['type'],
            'quantity': request.quantity,
            'purchase_price': price,
            'category': asset['category'],
        }).execute()

    if not result.data:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail='Failed to add asset',
        )

    if not existing.data:
        auto_subscribe(db, user_id, asset['category'])
    return _response(result.data[0], get_quote(symbol, asset['type']))


def update_asset(db: Client, user_id: str, asset_id: str, request: UpdateAssetRequest) -> AssetResponse:
    ownership = (
        db.table('portfolio')
        .select('*')
        .eq('id', asset_id)
        .eq('user_id', user_id)
        .execute()
    )
    if not ownership.data:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail='Asset not found',
        )

    result = db.table('portfolio').update({
        'quantity': request.quantity,
        'purchase_price': request.purchase_price,
    }).eq('id', asset_id).execute()

    if not result.data:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail='Failed to update asset',
        )

    row = result.data[0]
    return _response(row, get_quote(row['asset_symbol'], row['asset_type']))


def delete_asset(db: Client, user_id: str, asset_id: str) -> None:
    ownership = (
        db.table('portfolio')
        .select('id, category')
        .eq('id', asset_id)
        .eq('user_id', user_id)
        .execute()
    )
    if not ownership.data:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail='Asset not found',
        )

    category = ownership.data[0].get('category')
    db.table('portfolio').delete().eq('id', asset_id).execute()
    auto_unsubscribe(db, user_id, category)
