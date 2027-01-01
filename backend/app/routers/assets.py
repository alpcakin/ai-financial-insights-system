from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException, Query, status
from supabase import Client

from app.core.database import get_db
from app.dependencies import get_current_user
from app.models.asset import AddCatalogAssetRequest
from app.services.asset_catalog import asset_info, get_asset, listed_assets
from app.services.asset_search_service import add_to_catalog, search_assets
from app.services.price_history_service import price_currency

router = APIRouter(prefix="/assets", tags=["assets"])


@router.get("")
def list_assets(current_user: dict = Depends(get_current_user), db: Client = Depends(get_db)):
    return {"assets": [asset_info(asset) for asset in listed_assets(db)]}


@router.get("/search")
def search(
    q: Annotated[str, Query(min_length=1, max_length=50)],
    current_user: dict = Depends(get_current_user),
    db: Client = Depends(get_db),
):
    return {"results": search_assets(db, current_user["id"], q)}


@router.post("")
def add(
    request: AddCatalogAssetRequest,
    current_user: dict = Depends(get_current_user),
    db: Client = Depends(get_db),
):
    return add_to_catalog(db, current_user["id"], request.symbol)


@router.get("/{symbol}/currency")
def currency(
    symbol: str,
    current_user: dict = Depends(get_current_user),
    db: Client = Depends(get_db),
):
    asset = get_asset(db, symbol)
    if asset is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Unknown asset symbol")
    found = price_currency(asset["symbol"])
    if found is None:
        raise HTTPException(status.HTTP_502_BAD_GATEWAY, "Yahoo is unavailable, try again later")
    return {"currency": found}
