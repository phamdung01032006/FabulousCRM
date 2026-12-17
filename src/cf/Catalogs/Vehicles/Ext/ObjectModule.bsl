#If Server Or ThickClientOrdinaryApplication Or ExternalConnection Then

#Region EventHandlers

// Điền giá trị mặc định khi tạo hồ sơ xe mới.
//
Procedure Filling(FillingData, FillingText, StandardProcessing)

	If Not ValueIsFilled(IntakeDate) Then
		IntakeDate = BegOfDay(CurrentSessionDate());
	EndIf;

	If Not ValueIsFilled(Transmission) Then
		Transmission = Enums.TransmissionType.Automatic;
	EndIf;
	
		// Tự động sinh Description chuẩn nếu người dùng bỏ trống
	If Not ValueIsFilled(Description) Then
		DescriptionParts = New Array;
		ModelText = TrimAll(String(Model));
		VariantText = TrimAll(String(Variant));

		If ValueIsFilled(Variant) And ValueIsFilled(Model)
			And StrStartsWith(Upper(VariantText), Upper(ModelText)) Then
			// Tránh lặp tên Model nếu Variant đã chứa tên Model
			DescriptionParts.Add(VariantText);
		Else
			If ValueIsFilled(Model) Then
				DescriptionParts.Add(ModelText);
			EndIf;
			If ValueIsFilled(Variant) Then
				DescriptionParts.Add(VariantText);
			EndIf;
		EndIf;

		If ProductionYear > 0 Then
			// NG=0 để năm 2022 không bị định dạng thành 2,022
			DescriptionParts.Add(Format(ProductionYear, "NG=0"));
		EndIf;

		If ValueIsFilled(Color) Then
			DescriptionParts.Add(TrimAll(String(Color)));
		EndIf;

		Description = Left(StrConcat(DescriptionParts, " - "), Metadata().DescriptionLength);
	EndIf;

EndProcedure


// Kiểm tra VIN, thông số xe (V02) và kiểm soát sửa hồ sơ theo trạng thái kinh doanh (V03).
//
Procedure BeforeWrite(Cancel)

	If DataExchange.Load Then
		Return;
	EndIf;

	If Not AccessControlService.CheckVehicleEditor() Then
		Cancel = True;
		Return;
	EndIf;

	// V02: Chuẩn hóa và kiểm tra định dạng VIN
	NormalizedVIN = Upper(StrReplace(TrimAll(String(VIN)), " ", ""));
	If Not IsValidVIN(NormalizedVIN) Then
		ShowFieldError("VIN", "Số VIN phải gồm đúng 17 ký tự chữ in hoa (A-Z, không gồm I, O, Q) và chữ số (0-9).");
		Cancel = True;
		Return;
	EndIf;
	VIN = NormalizedVIN;

	// Khóa bảng Vehicles để chống trùng VIN đồng thời
	Lock = New DataLock;
	LockItem = Lock.Add("Catalog.Vehicles");
	LockItem.Mode = DataLockMode.Exclusive;
	Lock.Lock();

	If IsDuplicateVIN(NormalizedVIN, Ref) Then
		ShowFieldError("VIN", StrTemplate("Số VIN '%1' đã tồn tại trong hệ thống.", NormalizedVIN));
		Cancel = True;
		Return;
	EndIf;

	// Kiểm tra thông số kỹ thuật cơ bản
	If Not ValueIsFilled(Model) Then
		ShowFieldError("Model", "Vui lòng chọn Dòng xe (Model).");
		Cancel = True;
		Return;
	EndIf;

	If ValueIsFilled(Variant) And Not IsVariantBelongsToModel(Variant, Model) Then
		ShowFieldError("Variant", "Phiên bản (Variant) không thuộc Dòng xe (Model) đã chọn.");
		Cancel = True;
		Return;
	EndIf;

	CurrentYear = Year(CurrentSessionDate());
	If ProductionYear < 1980 Or ProductionYear > CurrentYear Then
		ShowFieldError("ProductionYear", StrTemplate("Năm sản xuất phải nằm trong khoảng 1980 - %1.", CurrentYear));
		Cancel = True;
		Return;
	EndIf;

	If Mileage < 0 Then
		ShowFieldError("Mileage", "Số km (Mileage) không được âm.");
		Cancel = True;
		Return;
	EndIf;

	If SeatCount <= 0 Then
		ShowFieldError("SeatCount", "Số chỗ ngồi (SeatCount) phải lớn hơn 0.");
		Cancel = True;
		Return;
	EndIf;

	If Not ValueIsFilled(Transmission) Or Transmission = Enums.TransmissionType.Any Then
		ShowFieldError("Transmission", "Hộp số của xe phải là Số sàn (Manual) hoặc Số tự động (Automatic).");
		Cancel = True;
		Return;
	EndIf;

	// V03: Kiểm soát sửa hồ sơ xe theo trạng thái hiện hành trong VehicleAvailability
	If Not IsNew() Then
		CurrentState = SalesValidationService.GetVehicleState(Ref);
		If CurrentState.Status = Enums.VehicleStatus.Reserved
			Or CurrentState.Status = Enums.VehicleStatus.Sold Then
			If HasProtectedFieldsChanged() Then
				ShowFieldError("VIN", StrTemplate(
					"Xe đang ở trạng thái %1, bị khóa sửa dữ liệu định danh và thông số giao dịch.",
					String(CurrentState.Status)));
				Cancel = True;
				Return;
			EndIf;
		ElsIf CurrentState.Status = Enums.VehicleStatus.Available Then
			If HasProtectedFieldsChanged() Then
				ShowFieldError("Model",
					"Xe đang mở bán (Available). Hãy lập phiếu tạm ngừng bán (VehicleRelease → SuspendSale) trước khi sửa thông số đối sánh.");
				Cancel = True;
				Return;
			EndIf;
		EndIf;
	EndIf;

EndProcedure

#EndRegion

#Region Private

Function IsValidVIN(NormalizedVIN)

	If StrLen(NormalizedVIN) <> 17 Then
		Return False;
	EndIf;

	AllowedChars = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ";
	For Index = 1 To 17 Do
		If Find(AllowedChars, Mid(NormalizedVIN, Index, 1)) = 0 Then
			Return False;
		EndIf;
	EndDo;
	
	AllowedChars = "0123456789ABCDEFGHJKLMNPRSTUVWXYZ"; // Bỏ I, O, Q theo ISO 3779

	Return True;

EndFunction

Function IsDuplicateVIN(NormalizedVIN, CurrentRef)

	Query = New Query;
	Query.Text =
	"SELECT TOP 1
	|	Vehicles.Ref AS Ref
	|FROM
	|	Catalog.Vehicles AS Vehicles
	|WHERE
	|	Vehicles.VIN = &VIN
	|	AND Vehicles.Ref <> &CurrentRef
	|	AND NOT Vehicles.DeletionMark";
	Query.SetParameter("VIN", NormalizedVIN);
	Query.SetParameter("CurrentRef", CurrentRef);

	Selection = Query.Execute().Select();
	Return Selection.Next();

EndFunction

Function IsVariantBelongsToModel(VariantRef, ModelRef)

	Query = New Query;
	Query.Text =
	"SELECT
	|	Variants.Model AS Model
	|FROM
	|	Catalog.VehicleVariants AS Variants
	|WHERE
	|	Variants.Ref = &VariantRef";
	Query.SetParameter("VariantRef", VariantRef);

	Selection = Query.Execute().Select();
	If Selection.Next() Then
		Return Selection.Model = ModelRef;
	EndIf;

	Return False;

EndFunction

Function HasProtectedFieldsChanged()

	Query = New Query;
	Query.Text =
	"SELECT
	|	Vehicles.VIN AS VIN,
	|	Vehicles.Model AS Model,
	|	Vehicles.Variant AS Variant,
	|	Vehicles.ProductionYear AS ProductionYear,
	|	Vehicles.Mileage AS Mileage,
	|	Vehicles.Transmission AS Transmission,
	|	Vehicles.SeatCount AS SeatCount,
	|	Vehicles.Color AS Color
	|FROM
	|	Catalog.Vehicles AS Vehicles
	|WHERE
	|	Vehicles.Ref = &Ref";
	Query.SetParameter("Ref", Ref);

	Selection = Query.Execute().Select();
	If Not Selection.Next() Then
		Return False;
	EndIf;

	Return Selection.VIN <> VIN
		Or Selection.Model <> Model
		Or Selection.Variant <> Variant
		Or Selection.ProductionYear <> ProductionYear
		Or Selection.Mileage <> Mileage
		Or Selection.Transmission <> Transmission
		Or Selection.SeatCount <> SeatCount
		Or Selection.Color <> Color;

EndFunction

Procedure ShowFieldError(FieldName, Text)

	Message = New UserMessage;
	Message.Text = Text;
	Message.Field = FieldName;
	Message.SetData(ThisObject);
	Message.Message();

EndProcedure

#EndRegion

#EndIf
