from datetime import date, timedelta
from typing import Annotated

from pydantic import BaseModel, StringConstraints, field_validator, model_validator

AssetSymbol = Annotated[str, StringConstraints(min_length=1, max_length=20, strip_whitespace=True)]
Currency = Annotated[str, StringConstraints(pattern=r'^[A-Z]{3}$')]


class AddAssetRequest(BaseModel):
    asset_symbol: AssetSymbol
    quantity: float
    purchase_price: float
    currency: Currency = 'USD'
    purchase_date: date | None = None

    @field_validator('quantity', 'purchase_price')
    @classmethod
    def must_be_positive(cls, v: float) -> float:
        if v <= 0:
            raise ValueError('must be greater than 0')
        return v

    @model_validator(mode='after')
    def foreign_price_needs_its_day(self):
        if self.currency != 'USD' and self.purchase_date is None:
            raise ValueError('purchase_date is required for a price that is not in dollars')
        # A day of slack: it may already be tomorrow where the user is.
        if self.purchase_date and self.purchase_date > date.today() + timedelta(days=1):
            raise ValueError('purchase_date cannot be in the future')
        return self


class UpdateAssetRequest(BaseModel):
    quantity: float
    purchase_price: float

    @field_validator('quantity', 'purchase_price')
    @classmethod
    def must_be_positive(cls, v: float) -> float:
        if v <= 0:
            raise ValueError('must be greater than 0')
        return v


class AssetResponse(BaseModel):
    id: str
    user_id: str
    asset_symbol: str
    asset_type: str
    quantity: float
    purchase_price: float
    current_price: float | None
    current_value: float | None
    daily_change: float | None
    daily_change_pct: float | None
    added_at: str


class HistoryPoint(BaseModel):
    day: str
    value: float


class PortfolioHistoryResponse(BaseModel):
    points: list[HistoryPoint]


class PortfolioResponse(BaseModel):
    assets: list[AssetResponse]
    total_value: float
    total_pnl: float
    total_pnl_pct: float
    total_daily_change: float
    total_daily_change_pct: float
