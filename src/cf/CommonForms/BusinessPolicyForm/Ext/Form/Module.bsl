&AtClient
Procedure MinimumDepositAmountOnChange(Item)
    ValidatePolicyField("MinimumDepositAmount", 10000000,
        "Tiền đặt cọc tối thiểu phải lớn hơn 0 đ (khuyến nghị từ 5,000,000 đ trở lên để đảm bảo cam kết giữ xe).");
EndProcedure

&AtClient
Procedure DefaultDepositDaysOnChange(Item)
    ValidatePolicyField("DefaultDepositDays", 7,
        "Số ngày giữ chỗ đặt cọc mặc định phải lớn hơn hoặc bằng 1 ngày (khuyến nghị 3–7 ngày).");
EndProcedure

&AtClient
Procedure DefaultDemandDaysOnChange(Item)
    ValidatePolicyField("DefaultDemandDays", 30,
        "Số ngày hiệu lực nhu cầu mặc định phải lớn hơn hoặc bằng 1 ngày (khuyến nghị 15–30 ngày).");
EndProcedure

&AtClient
Procedure ValidatePolicyField(FieldName, FallbackValue, WarningText)
    If ConstantsSet[FieldName] <= 0 Then
        ShowMessageBox(Undefined, WarningText);
        ConstantsSet[FieldName] = FallbackValue;
    EndIf;
EndProcedure
